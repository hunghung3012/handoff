"""Nhập catalog vào Postgres.

    uv run --extra import python -m estimator.catalog_import.run migrate
    uv run python -m estimator.catalog_import.run tt38        (định mức TT38 + giá 3 thành phố + công bố Đà Nẵng, TP.HCM)
    uv run --extra import python -m estimator.catalog_import.run norms <parquet CWICR tiếng Việt>
    uv run --extra import python -m estimator.catalog_import.run prices
    uv run --extra import python -m estimator.catalog_import.run materials   (chỉ dựng lại danh mục vật liệu C1)

Cấu hình: data/catalog/catalog.json (tài liệu nguồn, ánh xạ tên tài nguyên, công việc theo bề mặt, quy tắc lấy giá,
giá tạm). DATABASE_URL đọc từ services/estimator/.env. Chạy lại được: mỗi lệnh xoá dữ liệu cũ của phần mình rồi ghi lại
trong 1 transaction.
"""

from __future__ import annotations

import gzip
import hashlib
import json
import re
import sys
from collections import defaultdict
from decimal import Decimal
from pathlib import Path

from psycopg.types.json import Jsonb

from ..config import REPO_ROOT, get_settings
from ..db import connect, migrate
from ..materials import Category, PublishedRow, build_materials
from . import tt38
from .parse import grade_of
from .prices import PriceDoc, pdf_rows, write_documents, write_price_table

CONFIG = REPO_ROOT / "data" / "catalog" / "catalog.json"
PUBLISHED = REPO_ROOT / "data" / "catalog" / "published"


def load_config() -> dict:
    return json.loads(CONFIG.read_text(encoding="utf-8"), parse_float=Decimal)


def _conn():
    s = get_settings()
    if not s.database_url:
        sys.exit("Thiếu DATABASE_URL trong services/estimator/.env")
    return connect(s.database_url), s.catalog_schema


def upsert_documents(cur, schema: str, cfg: dict) -> None:
    """C2 [1.2]: cả hai phụ lục cũ dùng vùng của bảng giá Hà Nội."""
    for d in cfg["documents"]:
        region = d.get("region")
        if d["kind"] == "material_price" and "region" not in d:
            region = cfg["price_table"]["region"]
        sha = None
        if d.get("file"):
            p = REPO_ROOT / "data" / d["file"]
            sha = hashlib.sha256(p.read_bytes()).hexdigest() if p.exists() else None
        cur.execute(
            f"""INSERT INTO {schema}.documents AS doc
                (id, kind, title, issuer, doc_no, issued_on, url, file_sha256, note, region)
                VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)
                ON CONFLICT (id) DO UPDATE SET kind=excluded.kind, title=excluded.title, issuer=excluded.issuer,
                  doc_no=excluded.doc_no, issued_on=excluded.issued_on, url=excluded.url,
                  file_sha256=COALESCE(excluded.file_sha256, doc.file_sha256),
                  note=excluded.note, region=excluded.region""",
            (d["id"], d["kind"], d["title"], d["issuer"], d.get("doc_no"), d.get("issued_on"), d.get("url"), sha,
             d.get("note"), region),
        )


def upsert_resources(cur, schema: str, cfg: dict) -> None:
    for r in cfg["resources"]:
        cur.execute(
            f"""INSERT INTO {schema}.resources (id, name, kind, unit, note) VALUES (%s,%s,%s,%s,%s)
                ON CONFLICT (id) DO UPDATE SET name=excluded.name, kind=excluded.kind, unit=excluded.unit""",
            (r["id"], r["name"], r["kind"], r["unit"], r.get("note")),
        )


def resource_resolver(cfg: dict):
    """(tên trong định mức, chương AK.xx, bậc thợ) → resource id. Không khớp → None (ghi vào issues)."""
    rules = []
    for r in cfg["resources"]:
        for a in r["aliases"]:
            rules.append((a["name"].lower(), a.get("chapters"), a.get("grade"), r["id"]))

    def resolve(name: str, chapter: str, grade: str | None) -> str | None:
        n = name.strip().lower()
        for alias, chapters, g, rid in rules:
            if alias == n and (not chapters or chapter in chapters) and (g is None or g == grade):
                return rid
        return None

    return resolve


# ----------------------------------------------------------------------------- định mức
def import_tt38() -> None:
    """C2 [1.2]: nạp trọn bộ trong một transaction, kể cả tài liệu tham chiếu."""
    cfg = load_config()
    data = tt38.load_tt38()
    conn, schema = _conn()
    with conn:
        migrate(conn, schema)
        with conn.transaction(), conn.cursor() as cur:
            upsert_documents(cur, schema, cfg)
            upsert_documents(cur, schema, data)
            tt38.write_tt38(cur, schema, data, cfg)
            import_published_files(cur, schema, data)
            _ensure_category_resources(cur, schema, cfg)
            import_materials(cur, schema, cfg)
    print(f"TT38: {len(data['works'])} việc, {len(data['resources'])} tài nguyên, "
          f"{len(data['price_tables'])} bảng giá")


def import_norms(parquet: Path) -> None:
    """C2 [1.3]: TT12 chỉ dành cho schema chưa chuyển sang TT38."""
    import pandas as pd

    cfg = load_config()
    ncfg = cfg["norms"]
    chapters: dict[str, str] = ncfg["chapters"]
    df = pd.read_parquet(parquet)
    df = df[df["rate_code"].astype(str).str.match("|".join(re.escape(c) for c in chapters))]
    if ncfg.get("skip_codes_with_suffix"):
        df = df[~df["rate_code"].astype(str).str.contains("_")]
    resolve = resource_resolver(cfg)
    conn, schema = _conn()
    migrate(conn, schema)
    stats = defaultdict(int)
    with conn.transaction(), conn.cursor() as cur:
        if tt38.installed(cur, schema):
            sys.exit("Đã nạp TT38, không thể nạp chồng định mức TT12.")
        upsert_documents(cur, schema, cfg)
        upsert_resources(cur, schema, cfg)
        cur.execute(f"DELETE FROM {schema}.works")
        cur.execute(f"DELETE FROM {schema}.norms WHERE document_id = %s", (ncfg["document_id"],))
        for code, rows in df.groupby("rate_code", sort=True):
            first = rows.iloc[0]
            chapter = next(c for c in chapters if code.startswith(c))
            issues: list[str] = []
            params: dict = {}
            res: list[tuple] = []
            other_mat = other_mach = Decimal(0)
            for _, x in rows.iterrows():
                q = x["resource_quantity"]
                name = x["resource_name"]
                if pd.isna(q):
                    continue
                qd = Decimal(str(q))
                if pd.isna(name) or str(name).strip() in ("", "hao phí"):
                    # Dòng số không tên: thường là tham số phân loại của bảng (vd. diện tích viên gạch).
                    params.setdefault("unnamed_values", []).append(str(qd))
                    issues.append(f"dòng {x['row_type']} không tên, giá trị {qd} (đưa vào params)")
                    continue
                name = str(name).strip()
                unit = str(x["resource_unit"] or "").strip()
                if unit == "%":
                    if name.lower() == "vật liệu khác":
                        other_mat = qd
                    elif name.lower() == "máy khác":
                        other_mach = qd
                    else:
                        issues.append(f"tài nguyên % lạ: {name}")
                    continue
                rid = resolve(name, chapter, grade_of(x["personnel_operator_grade"]))
                if rid is None:
                    issues.append(f"chưa ánh xạ tài nguyên '{name}' ({unit}, bậc {x['personnel_operator_grade']})")
                    stats["unmapped"] += 1
                    continue
                res.append((rid, name, unit, qd))
            raw_name = str(first["rate_original_name"])
            if re.search(r"\b(xây dựng|chú:|Số lượng|Chiều|dày trát|\(cm\)|Tiết|diện)\b", raw_name):
                issues.append("tên trong bản số hoá trộn chữ từ tiêu đề bảng, cần đối chiếu văn bản gốc")
            if not res:
                stats["empty"] += 1
                continue
            cur.execute(
                f"""INSERT INTO {schema}.norms (code, document_id, chapter, name, unit, work_composition, verified,
                      issues, params, other_material_pct, other_machine_pct)
                    VALUES (%s,%s,%s,%s,%s,%s,false,%s,%s,%s,%s)""",
                (code, ncfg["document_id"], chapter, raw_name, re.sub(r"^1\s*", "", str(first["rate_unit"]).strip()),
                 None if pd.isna(first["work_composition_text"]) else str(first["work_composition_text"]),
                 Jsonb(issues), Jsonb(params), other_mat, other_mach),
            )
            for seq, (rid, name, unit, qd) in enumerate(res, start=1):
                cur.execute(
                    f"""INSERT INTO {schema}.norm_resources (norm_code, seq, resource_id, source_name, unit, coef)
                        VALUES (%s,%s,%s,%s,%s,%s)""",
                    (code, seq, rid, name, unit, qd),
                )
            stats["norms"] += 1
            stats["with_issues"] += bool(issues)
        for w in cfg["works"]:
            cur.execute(
                f"INSERT INTO {schema}.works (surface, work, norm_code, label) VALUES (%s,%s,%s,%s)",
                (w["surface"], w["work"], w["norm_code"], w["label"]),
            )
    conn.close()
    print(f"Định mức: {stats['norms']} mã ({stats['with_issues']} có ghi chú cần đối chiếu), "
          f"{stats['unmapped']} dòng tài nguyên chưa ánh xạ, {stats['empty']} mã bỏ (không có tài nguyên)")


# ----------------------------------------------------------------------------- giá
def _ensure_category_resources(cur, schema: str, cfg: dict) -> None:
    """C2 [1.3]: giữ tên và đơn vị TT38, chỉ bổ sung tài nguyên còn thiếu của C1."""
    linked = {c.get("resource_id") for c in cfg["material_categories"]}
    cur.executemany(
        f"""INSERT INTO {schema}.resources (id, name, kind, unit)
            VALUES (%s,%s,%s,%s) ON CONFLICT (id) DO NOTHING""",
        [(r["id"], r["name"], r["kind"], r["unit"]) for r in cfg["resources"] if r["id"] in linked],
    )


def prepare_price_import(cur, schema: str, cfg: dict) -> bool:
    """C2 [1.3]: chuẩn bị khóa ngoại cho PDF và cho biết đã chuyển sang TT38 chưa."""
    if tt38.installed(cur, schema):
        _ensure_category_resources(cur, schema, cfg)
        return True
    upsert_documents(cur, schema, cfg)
    upsert_resources(cur, schema, cfg)
    return False


def import_prices() -> None:
    """C2 [1.3]: khi đã nạp TT38, PDF Hà Nội chỉ cập nhật công bố và danh mục C1."""
    cfg = load_config()
    conn, schema = _conn()
    migrate(conn, schema)
    pt = cfg["price_table"]
    with conn.transaction(), conn.cursor() as cur:
        has_tt38 = prepare_price_import(cur, schema, cfg)
        published: dict[str, list[dict]] = {}
        docs = []
        for d in cfg["documents"]:
            if d["kind"] != "material_price" or not d.get("file"):
                continue
            path = REPO_ROOT / "data" / d["file"]
            if not path.exists():
                sys.exit(f"Thiếu file {path} (tải từ {d['url']})")
            rows = list(pdf_rows(path))
            published[d["id"]] = rows
            docs.append(PriceDoc(id=d["id"], title=d["title"], issuer=d["issuer"], rows=rows, doc_no=d.get("doc_no"),
                                 issued_on=d.get("issued_on"), url=d.get("url"),
                                 file_sha256=hashlib.sha256(path.read_bytes()).hexdigest(), note=d.get("note"),
                                 region=pt["region"]))
        for x in write_documents(cur, schema, docs):
            print(f"{x['id']}: {x['rows']} dòng, {x['priced']} đọc được giá")
        if has_tt38:
            print(f"Giữ nguyên bảng giá TT38 {pt['id']}")
        else:
            s = write_price_table(cur, schema, {**pt, "note": "Giá vật liệu: Sở XD Hà Nội. Xem prices.basis/note."},
                                  published, cfg)
            for p in s.prices:
                print(f"  {p['resource_id']}: {p['min']} / {p['median']} / {p['max']} ({p['kept']} sp)")
            for r in s.unmatched_rules:
                print(f"  ! {r}: không có dòng giá khớp quy tắc")
            if s.missing_resources:
                print("  ! công việc chọn được còn thiếu giá:", ", ".join(s.missing_resources))
        import_materials(cur, schema, cfg)
    conn.close()


def import_published_files(cur, schema: str, data: dict) -> None:
    """C1 [3.1]: dòng công bố giá đọc từ Excel của Sở (data/catalog/published/*.json.gz) → published_prices."""
    docs = {d["id"]: d for d in data["documents"]}
    out = []
    for path in sorted(PUBLISHED.glob("*.json.gz")):
        raw = path.read_bytes()
        f = json.loads(gzip.decompress(raw))
        d = docs[f["document_id"]]
        out.append(PriceDoc(
            id=d["id"], title=d["title"], issuer=d["issuer"], doc_no=d.get("doc_no"), issued_on=d.get("issued_on"),
            region=f["region"], file_sha256=hashlib.sha256(raw).hexdigest(),
            rows=[{"page": r["row"], "grp": r["grp"], "name": r["name"], "unit": r["unit"], "standard": None, "spec": None,
                   "manufacturer": r["manufacturer"], "origin": None, "price": Decimal(r["price"]),
                   "raw": {"ref": r["ref"], "unit_fixed": r["unit_fixed"]}} for r in f["rows"]],
        ))
    for x in write_documents(cur, schema, out):
        print(f"{x['id']}: {x['rows']} dòng công bố giá")


def import_materials(cur, schema: str, cfg: dict) -> None:
    """C1: published_prices → material_categories + materials (xoá rồi ghi lại, cùng transaction của lệnh gọi)."""
    cats = [Category.from_config(c, i) for i, c in enumerate(cfg["material_categories"])]
    # C1 [3.1]: dựng riêng từng khu vực để giá lệch được so với trung vị của chính thành phố đó.
    by_region: dict[str | None, list[PublishedRow]] = defaultdict(list)
    for r in cur.execute(
        f"""SELECT p.id, p.document_id, p.page, p.grp, p.name, p.unit, p.spec, p.manufacturer, p.price_vnd, p.raw, d.region
            FROM {schema}.published_prices p JOIN {schema}.documents d ON d.id = p.document_id
            WHERE p.price_vnd IS NOT NULL ORDER BY p.id"""
    ).fetchall():
        raw = r[9] if isinstance(r[9], dict) else {}
        by_region[r[10]].append(PublishedRow(
            id=r[0], document_id=r[1], page=r[2], grp=r[3], name=r[4], unit=r[5], spec=r[6], manufacturer=r[7],
            price=Decimal(r[8]), ref=raw.get("ref"), unit_fixed=bool(raw.get("unit_fixed")),
        ))
    mats = []
    for region, rows in by_region.items():
        built = build_materials(rows, cats)
        kept = {m.published_price_id for m in built}
        print(f"  {region or 'không rõ khu vực'}: giữ {len(kept)}/{len(rows)} dòng có giá")
        mats.extend(built)
    cur.execute(f"DELETE FROM {schema}.materials")
    cur.execute(f"DELETE FROM {schema}.material_categories")
    cur.executemany(
        f"INSERT INTO {schema}.material_categories (id, name, resource_id, unit, sort, keep_unit) VALUES (%s,%s,%s,%s,%s,%s)",
        [(c.id, c.name, c.resource_id, c.unit, c.sort, c.keep_unit) for c in cats],
    )
    cur.executemany(
        f"""INSERT INTO {schema}.materials (id, category_id, published_price_id, document_id, page, name, brand, spec,
              size_label, source_unit, source_price, unit, unit_price, conversion, vat_included, verified, issues, search, source_ref)
            VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)""",
        [(m.id, m.category_id, m.published_price_id, m.document_id, m.page, m.name, m.brand, m.spec, m.size_label,
          m.source_unit, m.source_price, m.unit, m.unit_price, m.conversion, m.vat_included, m.verified,
          Jsonb(list(m.issues)), m.search, m.source_ref) for m in mats],
    )
    for c in cats:
        ms = [m for m in mats if m.category_id == c.id]
        ok = sum(m.verified for m in ms)
        sel = sum(m.unit_price is not None for m in ms)
        print(f"  vật liệu {c.id}: {len(ms)} sp, {sel} chọn được, {ok} đã kiểm chứng")


def rebuild_materials() -> None:
    """C2 [1.3]: bổ sung tài nguyên của nhóm C1 khi TT38 được nạp trước PDF."""
    conn, schema = _conn()
    migrate(conn, schema)
    with conn.transaction(), conn.cursor() as cur:
        cfg = load_config()
        if tt38.installed(cur, schema):
            _ensure_category_resources(cur, schema, cfg)
        import_materials(cur, schema, cfg)
    conn.close()


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "migrate":
        conn, schema = _conn()
        print("Đã chạy:", migrate(conn, schema) or "(không có migration mới)")
    elif cmd == "tt38":
        import_tt38()
    elif cmd == "norms" and len(sys.argv) > 2:
        import_norms(Path(sys.argv[2]))
    elif cmd == "prices":
        import_prices()
    elif cmd == "materials":
        rebuild_materials()
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
