"""C2 [1.2]: đọc và thay bộ định mức, công việc, đơn giá từ works.json."""

import json
from decimal import Decimal, InvalidOperation
from pathlib import Path

from psycopg.types.json import Jsonb

from ..config import REPO_ROOT

WORKS_FILE = REPO_ROOT / "data" / "catalog" / "tt38" / "works.json"
TABLE_IDS = {
    "da-nang": "da-nang-2026m11",
    "ha-noi": "ha-noi-2026q3",
    "ho-chi-minh": "ho-chi-minh-2026m11",
}
BASES = {"published", "borrowed", "nearest", "computed", "reference", "estimated"}


def load_tt38(path: Path = WORKS_FILE) -> dict:
    """C2 [1.2]: đọc số thập phân trực tiếp, không qua float."""
    return json.loads(path.read_text(encoding="utf-8"), parse_float=Decimal)


def installed(cur, schema: str) -> bool:
    """C2 [1.3]: migration có thể đã chạy nhưng dữ liệu vẫn là TT12."""
    return cur.execute(f"SELECT EXISTS (SELECT 1 FROM {schema}.work_items)").fetchone()[0]


def _price_values(price: dict, rid: str, region: str) -> tuple[Decimal, Decimal, Decimal]:
    """C2 [1.2]: đơn giá 0 vẫn hợp lệ khi đã tính trong bộ sản phẩm."""
    try:
        low, mid, high = (Decimal(price[key]) for key in ("min", "median", "max"))
    except (KeyError, TypeError, InvalidOperation) as exc:
        raise ValueError(f"Thiếu hoặc sai giá {rid} tại {region}") from exc
    if not all(x.is_finite() for x in (low, mid, high)) or not 0 <= low <= mid <= high:
        raise ValueError(f"Khoảng giá không hợp lệ: {rid} tại {region}")
    return low, mid, high


def validate_tt38(data: dict, cfg: dict) -> None:
    """C2 [1.2]: kiểm ngay trên bộ mới, không cho dữ liệu trong DB bù phần thiếu."""
    codes = {w["code"] for w in data["works"]}
    norms = {n["code"]: n for n in data["norms"]}
    if len(data["works"]) != 668 or len(codes) != 668:
        raise ValueError("TT38 cần đúng 668 việc khác mã")
    if len(data["norms"]) != 668 or norms.keys() != codes:
        raise ValueError("Mã định mức TT38 không khớp 668 việc")
    if any(w["norm_code"] not in norms for w in cfg["works"]):
        raise ValueError("Thiếu định mức TT38 cho công việc cũ")
    tables = {t["region"]: t["id"] for t in data["price_tables"]}
    if tables != TABLE_IDS or len(data["price_tables"]) != len(TABLE_IDS):
        raise ValueError("TT38 cần đúng ba bảng giá theo thành phố")
    categories = {c["id"] for c in cfg["material_categories"]}
    resources = {r["id"]: r for r in data["resources"]}
    if len(resources) != len(data["resources"]):
        raise ValueError("Trùng mã tài nguyên TT38")
    for code, norm in norms.items():
        if not norm["resources"]:
            raise ValueError(f"Thiếu tài nguyên cho {code}")
        for line in norm["resources"]:
            if line["id"] not in resources:
                raise ValueError(f"Thiếu tài nguyên {line['id']} cho {code}")
    for rid, resource in resources.items():
        if resource["category_id"] is not None and resource["category_id"] not in categories:
            raise ValueError(f"Sai nhóm vật liệu của {rid}")
        for region in tables:
            price = (resource.get("prices") or {}).get(region)
            if not price:
                raise ValueError(f"Thiếu giá {rid} tại {region}")
            _price_values(price, rid, region)
            origin = price.get("from")
            if price.get("basis") == "borrowed":
                if origin not in tables or origin == region:
                    raise ValueError(f"Sai nguồn giá mượn {rid} tại {region}")
            elif price.get("basis") not in BASES or origin is not None:
                raise ValueError(f"Sai nguồn giá {rid} tại {region}")


def _document_id(resource: dict, price: dict, table: dict, tables: dict, cfg: dict) -> str | None:
    """C2 [1.2]: truy nguồn theo loại tài nguyên và thành phố thực sự công bố."""
    if price["basis"] in ("estimated", "computed", "reference"):
        return None
    source = tables[price["from"]] if price["basis"] == "borrowed" else table
    document = source[resource["kind"] + "_document"]
    # Bảng Hà Nội trỏ mặc định PL2, một số dòng ghi rõ PL1 trong ghi chú.
    if source["id"] == cfg["price_table"]["id"] and price["note"].lower().startswith("pl1 "):
        return next(d["id"] for d in cfg["documents"] if d["id"].endswith("-pl1"))
    return document


def _write_prices(cur, schema: str, data: dict, cfg: dict) -> None:
    """C2 [1.2]: thay đúng ba kỳ gốc, giữ nguyên các kỳ J1 khác."""
    tables = {t["region"]: t for t in data["price_tables"]}
    for region, t in tables.items():
        cur.execute(
            f"""INSERT INTO {schema}.price_tables (id, region, period, as_of)
                VALUES (%s,%s,%s,%s)
                ON CONFLICT (id) DO UPDATE SET as_of=excluded.as_of, note=NULL""",
            (t["id"], region, t["period"], t["as_of"]),
        )
        cur.execute(f"DELETE FROM {schema}.prices WHERE price_table_id=%s", (t["id"],))
        rows = []
        for resource in data["resources"]:
            p = resource["prices"][region]
            rows.append((
                t["id"], resource["id"], *_price_values(p, resource["id"], region),
                p["basis"], p.get("from"), _document_id(resource, p, t, tables, cfg),
                p["samples"], p["note"],
            ))
        cur.executemany(
            f"""INSERT INTO {schema}.prices
                (price_table_id, resource_id, min, median, max, basis, borrowed_from,
                 document_id, sample_size, note) VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)""",
            rows,
        )


def write_tt38(cur, schema: str, data: dict, cfg: dict) -> None:
    """C2 [1.2, 1.4]: thay TT12 bằng định mức TT38 đã đối chiếu trong transaction của nơi gọi."""
    validate_tt38(data, cfg)
    doc_id, = (d["id"] for d in data["documents"] if d["kind"] == "norm")
    cur.execute(f"DELETE FROM {schema}.works")
    cur.execute(
        f"DELETE FROM {schema}.norms WHERE document_id IN (%s,%s)",
        (cfg["norms"]["document_id"], doc_id),
    )
    cur.execute(f"DELETE FROM {schema}.work_groups")
    cur.executemany(
        f"""INSERT INTO {schema}.resources (id, name, kind, unit, category_id)
            VALUES (%s,%s,%s,%s,%s) ON CONFLICT (id) DO UPDATE SET
            name=excluded.name, kind=excluded.kind, unit=excluded.unit, category_id=excluded.category_id""",
        [(r["id"], r["name"], r["kind"], r["unit"], r["category_id"]) for r in data["resources"]],
    )
    cur.executemany(
        f"""INSERT INTO {schema}.norms
            (code, document_id, chapter, name, unit, params, other_material_pct, other_machine_pct, verified)
            VALUES (%s,%s,%s,%s,%s,%s,%s,%s,true)""",
        [(n["code"], doc_id, n["code"][:5], n["name"], n["unit"], Jsonb({"page": n["page"]}),
          Decimal(n["other_material_pct"]), Decimal(n["other_machine_pct"])) for n in data["norms"]],
    )
    cur.executemany(
        f"""INSERT INTO {schema}.norm_resources
            (norm_code, seq, resource_id, source_name, unit, coef) VALUES (%s,%s,%s,%s,%s,%s)""",
        [(n["code"], seq, r["id"], r["name"], r["unit"], Decimal(r["coef"]))
         for n in data["norms"] for seq, r in enumerate(n["resources"], 1)],
    )
    cur.executemany(
        f"INSERT INTO {schema}.work_groups (id, name, sort) VALUES (%s,%s,%s)",
        [(g["id"], g["name"], g["sort"]) for g in data["groups"]],
    )
    cur.executemany(
        f"""INSERT INTO {schema}.work_items
            (norm_code, label, grp, kind, unit, surfaces, common_rank, has_estimated, search, note)
            VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)""",
        [(w["code"], w["label"], w["group"], w["kind"], w["unit"], w["surfaces"],
          w["common_rank"], w["has_estimated"], w["search"], w["note"]) for w in data["works"]],
    )
    cur.executemany(
        f"INSERT INTO {schema}.works (surface, work, norm_code, label) VALUES (%s,%s,%s,%s)",
        [(w["surface"], w["work"], w["norm_code"], w["label"]) for w in cfg["works"]],
    )
    _write_prices(cur, schema, data, cfg)
    unused = [row[0] for row in cur.execute(
        f"""SELECT id FROM {schema}.resources r
            WHERE NOT EXISTS (SELECT 1 FROM {schema}.norm_resources n WHERE n.resource_id=r.id)
              AND NOT EXISTS (SELECT 1 FROM {schema}.material_categories c WHERE c.resource_id=r.id)"""
    ).fetchall()]
    if unused:
        cur.execute(f"DELETE FROM {schema}.prices WHERE resource_id = ANY(%s)", (unused,))
        cur.execute(f"DELETE FROM {schema}.resources WHERE id = ANY(%s)", (unused,))
