"""Nhập catalog vào Postgres.

    uv run --extra import python -m estimator.catalog_import.run migrate
    uv run --extra import python -m estimator.catalog_import.run norms <parquet CWICR tiếng Việt>
    uv run --extra import python -m estimator.catalog_import.run prices
    uv run --extra import python -m estimator.catalog_import.run materials   (chỉ dựng lại danh mục vật liệu C1)

Cấu hình: data/catalog/catalog.json (tài liệu nguồn, ánh xạ tên tài nguyên, công việc theo bề mặt, quy tắc lấy giá,
giá tạm). DATABASE_URL đọc từ services/estimator/.env. Chạy lại được: mỗi lệnh xoá dữ liệu cũ của phần mình rồi ghi lại
trong 1 transaction.
"""

from __future__ import annotations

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
from .parse import grade_of, norm_unit, parse_price, summarize

CONFIG = REPO_ROOT / "data" / "catalog" / "catalog.json"


def load_config() -> dict:
    return json.loads(CONFIG.read_text(encoding="utf-8"))


def _conn():
    s = get_settings()
    if not s.database_url:
        sys.exit("Thiếu DATABASE_URL trong services/estimator/.env")
    return connect(s.database_url), s.catalog_schema


def upsert_documents(cur, schema: str, cfg: dict) -> None:
    for d in cfg["documents"]:
        sha = None
        if d.get("file"):
            p = REPO_ROOT / "data" / d["file"]
            sha = hashlib.sha256(p.read_bytes()).hexdigest() if p.exists() else None
        cur.execute(
            f"""INSERT INTO {schema}.documents (id, kind, title, issuer, doc_no, issued_on, url, file_sha256, note)
                VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s)
                ON CONFLICT (id) DO UPDATE SET kind=excluded.kind, title=excluded.title, issuer=excluded.issuer,
                  doc_no=excluded.doc_no, issued_on=excluded.issued_on, url=excluded.url,
                  file_sha256=excluded.file_sha256, note=excluded.note""",
            (d["id"], d["kind"], d["title"], d["issuer"], d.get("doc_no"), d.get("issued_on"), d.get("url"), sha,
             d.get("note")),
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
def import_norms(parquet: Path) -> None:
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
COLS = ["stt", "grp", "name", "unit", "standard", "spec", "manufacturer", "origin", "condition", "transport", "note"]


def pdf_rows(pdf_path: Path):
    """Bảng trong PDF công bố giá → dòng có tên + giá. Ô trống kế thừa nhóm/nhà sản xuất của dòng trên (ô gộp)."""
    import pdfplumber

    grp = manufacturer = None
    with pdfplumber.open(pdf_path) as pdf:
        for page_no, page in enumerate(pdf.pages, start=1):
            for table in page.extract_tables():
                for row in table:
                    cells = [(c or "").replace("\n", " ").strip() for c in row]
                    if len(cells) < 5:
                        continue
                    d = dict(zip(COLS, cells[:-1], strict=False))
                    grp = d.get("grp") or grp
                    manufacturer = d.get("manufacturer") or manufacturer
                    name = d.get("name") or ""
                    if not name:
                        continue
                    yield {
                        "page": page_no,
                        "grp": grp,
                        "name": name,
                        "unit": d.get("unit") or None,
                        "standard": d.get("standard") or None,
                        "spec": d.get("spec") or None,
                        "manufacturer": manufacturer,
                        "origin": d.get("origin") or None,
                        "price": parse_price(cells[-1]),
                        "raw": cells,
                    }


def import_prices() -> None:
    cfg = load_config()
    conn, schema = _conn()
    migrate(conn, schema)
    pt = cfg["price_table"]
    with conn.transaction(), conn.cursor() as cur:
        upsert_documents(cur, schema, cfg)
        upsert_resources(cur, schema, cfg)
        published: dict[str, list[dict]] = {}
        for d in cfg["documents"]:
            if d["kind"] != "material_price" or not d.get("file"):
                continue
            path = REPO_ROOT / "data" / d["file"]
            if not path.exists():
                sys.exit(f"Thiếu file {path} (tải từ {d['url']})")
            rows = list(pdf_rows(path))
            published[d["id"]] = rows
            cur.execute(f"DELETE FROM {schema}.published_prices WHERE document_id = %s", (d["id"],))
            cur.executemany(
                f"""INSERT INTO {schema}.published_prices (document_id, page, grp, name, unit, standard, spec,
                      manufacturer, origin, price_vnd, raw) VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)""",
                [(d["id"], r["page"], r["grp"], r["name"], r["unit"], r["standard"], r["spec"], r["manufacturer"],
                  r["origin"], r["price"], Jsonb(r["raw"])) for r in rows],
            )
            print(f"{d['id']}: {len(rows)} dòng, {sum(r['price'] is not None for r in rows)} đọc được giá")

        cur.execute(
            f"""INSERT INTO {schema}.price_tables (id, region, period, as_of, note) VALUES (%s,%s,%s,%s,%s)
                ON CONFLICT (id) DO UPDATE SET as_of=excluded.as_of""",
            (pt["id"], pt["region"], pt["period"], pt["as_of"], "Giá vật liệu: Sở XD Hà Nội. Xem prices.basis/note."),
        )
        cur.execute(f"DELETE FROM {schema}.prices WHERE price_table_id = %s", (pt["id"],))
        for rule in cfg["published_rules"]:
            match = re.compile(rule["match"], re.IGNORECASE)
            excl = re.compile(rule["exclude"], re.IGNORECASE) if rule.get("exclude") else None
            spec = re.compile(rule["spec_match"], re.IGNORECASE) if rule.get("spec_match") else None
            units = {norm_unit(k): Decimal(str(v)) for k, v in rule["units"].items()}
            picked = []
            for doc in rule["documents"]:
                for r in published.get(doc, []):
                    text = f"{r['grp'] or ''} {r['name']}"
                    if r["price"] is None or not match.search(text) or (excl and excl.search(text)):
                        continue
                    if spec and not spec.search(r["spec"] or ""):
                        continue
                    factor = units.get(norm_unit(r["unit"]))
                    if factor is None:
                        continue
                    picked.append((r, doc, r["price"] * factor))
            if not picked:
                print(f"  ! {rule['resource_id']}: không có dòng giá khớp quy tắc")
                continue
            s = summarize([v for *_, v in picked])
            sources = [{"page": r["page"], "name": r["name"], "manufacturer": r["manufacturer"], "unit": r["unit"],
                        "price": str(r["price"]), "per_unit": str(v.quantize(Decimal(1)))} for r, _, v in picked]
            cur.execute(
                f"""INSERT INTO {schema}.prices (price_table_id, resource_id, min, median, max, basis, document_id,
                      sample_size, verified, note, sources) VALUES (%s,%s,%s,%s,%s,'published',%s,%s,%s,%s,%s)""",
                (pt["id"], rule["resource_id"], s["min"], s["median"], s["max"], picked[0][1], s["kept"],
                 s["kept"] >= 3,
                 f"P10/trung vị/P90 của {s['kept']} sản phẩm trong công bố (bỏ {s['dropped']} giá lệch > 4 lần trung vị)",
                 Jsonb(sources)),
            )
            print(f"  {rule['resource_id']}: {s['min']} / {s['median']} / {s['max']} ({s['kept']} sp)")
        for p in cfg["provisional_prices"]:
            cur.execute(
                f"""INSERT INTO {schema}.prices (price_table_id, resource_id, min, median, max, basis, document_id,
                      sample_size, verified, note) VALUES (%s,%s,%s,%s,%s,'provisional','handoff-provisional',0,false,%s)
                    ON CONFLICT (price_table_id, resource_id) DO NOTHING""",
                (pt["id"], p["resource_id"], p["min"], p["median"], p["max"], p["note"]),
            )
        missing = cur.execute(
            f"""SELECT DISTINCT nr.resource_id FROM {schema}.norm_resources nr
                JOIN {schema}.works w ON w.norm_code = nr.norm_code
                WHERE NOT EXISTS (SELECT 1 FROM {schema}.prices p WHERE p.price_table_id = %s
                                  AND p.resource_id = nr.resource_id)""",
            (pt["id"],),
        ).fetchall()
        if missing:
            print("  ! công việc chọn được còn thiếu giá:", ", ".join(m[0] for m in missing))
        import_materials(cur, schema, cfg)
    conn.close()


def import_materials(cur, schema: str, cfg: dict) -> None:
    """C1: published_prices → material_categories + materials (xoá rồi ghi lại, cùng transaction của lệnh gọi)."""
    cats = [Category.from_config(c, i) for i, c in enumerate(cfg["material_categories"])]
    rows = [
        PublishedRow(id=r[0], document_id=r[1], page=r[2], grp=r[3], name=r[4], unit=r[5], spec=r[6],
                     manufacturer=r[7], price=Decimal(r[8]))
        for r in cur.execute(
            f"""SELECT id, document_id, page, grp, name, unit, spec, manufacturer, price_vnd
                FROM {schema}.published_prices WHERE price_vnd IS NOT NULL ORDER BY id"""
        ).fetchall()
    ]
    mats = build_materials(rows, cats)
    cur.execute(f"DELETE FROM {schema}.materials")
    cur.execute(f"DELETE FROM {schema}.material_categories")
    cur.executemany(
        f"INSERT INTO {schema}.material_categories (id, name, resource_id, unit, sort) VALUES (%s,%s,%s,%s,%s)",
        [(c.id, c.name, c.resource_id, c.unit, c.sort) for c in cats],
    )
    cur.executemany(
        f"""INSERT INTO {schema}.materials (id, category_id, published_price_id, document_id, page, name, brand, spec,
              size_label, source_unit, source_price, unit, unit_price, conversion, vat_included, verified, issues, search)
            VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)""",
        [(m.id, m.category_id, m.published_price_id, m.document_id, m.page, m.name, m.brand, m.spec, m.size_label,
          m.source_unit, m.source_price, m.unit, m.unit_price, m.conversion, m.vat_included, m.verified,
          Jsonb(list(m.issues)), m.search) for m in mats],
    )
    for c in cats:
        ms = [m for m in mats if m.category_id == c.id]
        ok = sum(m.verified for m in ms)
        sel = sum(m.unit_price is not None for m in ms)
        print(f"  vật liệu {c.id}: {len(ms)} sp, {sel} chọn được, {ok} đã kiểm chứng")


def rebuild_materials() -> None:
    conn, schema = _conn()
    migrate(conn, schema)
    with conn.transaction(), conn.cursor() as cur:
        import_materials(cur, schema, load_config())
    conn.close()


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "migrate":
        conn, schema = _conn()
        print("Đã chạy:", migrate(conn, schema) or "(không có migration mới)")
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
