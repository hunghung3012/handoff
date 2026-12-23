"""Nạp công bố giá vật liệu (J1): PDF → dòng giá nguyên văn → giá tài nguyên theo quy tắc → bảng giá.

Dùng chung cho lệnh `catalog_import.run prices` (cấu hình data/catalog/catalog.json) và API admin
`POST /admin/price-imports` (admin tải PDF lên). Ghi trong transaction của nơi gọi; không tự commit.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from decimal import Decimal
from pathlib import Path

from psycopg.types.json import Jsonb

from .parse import norm_unit, parse_price, summarize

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


@dataclass
class PriceDoc:
    """C2 [1.3]: lưu vùng công bố của từng tài liệu J1."""

    id: str
    title: str
    issuer: str
    rows: list[dict]
    doc_no: str | None = None
    issued_on: str | None = None
    url: str | None = None
    file_sha256: str | None = None
    note: str | None = None
    region: str | None = None


@dataclass
class ImportSummary:
    table_id: str
    documents: list[dict] = field(default_factory=list)
    prices: list[dict] = field(default_factory=list)
    unmatched_rules: list[str] = field(default_factory=list)
    provisional: list[str] = field(default_factory=list)
    missing_resources: list[str] = field(default_factory=list)


def write_documents(cur, schema: str, docs: list[PriceDoc]) -> list[dict]:
    """C2 [1.3]: ghi vùng và dòng giá nguyên văn của chính tài liệu đó."""
    out = []
    for d in docs:
        cur.execute(
            f"""INSERT INTO {schema}.documents (id, kind, title, issuer, doc_no, issued_on, url, file_sha256, note, region)
                VALUES (%s,'material_price',%s,%s,%s,%s,%s,%s,%s,%s)
                ON CONFLICT (id) DO UPDATE SET title=excluded.title, issuer=excluded.issuer, doc_no=excluded.doc_no,
                  issued_on=excluded.issued_on, url=excluded.url, file_sha256=excluded.file_sha256,
                  note=excluded.note, region=excluded.region""",
            (d.id, d.title, d.issuer, d.doc_no, d.issued_on, d.url, d.file_sha256, d.note, d.region),
        )
        cur.execute(f"DELETE FROM {schema}.published_prices WHERE document_id = %s", (d.id,))
        cur.executemany(
            f"""INSERT INTO {schema}.published_prices (document_id, page, grp, name, unit, standard, spec,
                  manufacturer, origin, price_vnd, raw) VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)""",
            [(d.id, r["page"], r["grp"], r["name"], r["unit"], r["standard"], r["spec"], r["manufacturer"],
              r["origin"], r["price"], Jsonb(r["raw"])) for r in d.rows],
        )
        out.append({"id": d.id, "title": d.title, "rows": len(d.rows),
                    "priced": sum(r["price"] is not None for r in d.rows)})
    return out


def write_price_table(cur, schema: str, table: dict, published: dict[str, list[dict]], cfg: dict,
                      rule_documents=None) -> ImportSummary:
    """C2 [1.3]: bảng giá `table` {id, region, period, as_of, note}: giá công bố theo `cfg.published_rules` (P10 / trung vị /
    P90, bỏ giá lệch > 4 lần) + giá tạm `cfg.provisional_prices` cho tài nguyên chưa có. `rule_documents(rule)` chọn
    tài liệu áp quy tắc (mặc định: rule["documents"] của cấu hình)."""
    pick_docs = rule_documents or (lambda rule: rule["documents"])
    s = ImportSummary(table_id=table["id"])
    cur.execute(
        f"""INSERT INTO {schema}.price_tables (id, region, period, as_of, note) VALUES (%s,%s,%s,%s,%s)
            ON CONFLICT (id) DO UPDATE SET as_of=excluded.as_of, note=excluded.note""",
        (table["id"], table["region"], table["period"], table["as_of"], table.get("note")),
    )
    cur.execute(f"DELETE FROM {schema}.prices WHERE price_table_id = %s", (table["id"],))
    for rule in cfg["published_rules"]:
        match = re.compile(rule["match"], re.IGNORECASE)
        excl = re.compile(rule["exclude"], re.IGNORECASE) if rule.get("exclude") else None
        spec = re.compile(rule["spec_match"], re.IGNORECASE) if rule.get("spec_match") else None
        units = {norm_unit(k): Decimal(str(v)) for k, v in rule["units"].items()}
        picked = []
        for doc in pick_docs(rule):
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
            s.unmatched_rules.append(rule["resource_id"])
            continue
        sm = summarize([v for *_, v in picked])
        sources = [{"page": r["page"], "name": r["name"], "manufacturer": r["manufacturer"], "unit": r["unit"],
                    "price": str(r["price"]), "per_unit": str(v.quantize(Decimal(1)))} for r, _, v in picked]
        cur.execute(
            f"""INSERT INTO {schema}.prices (price_table_id, resource_id, min, median, max, basis, document_id,
                  sample_size, verified, note, sources) VALUES (%s,%s,%s,%s,%s,'published',%s,%s,%s,%s,%s)""",
            (table["id"], rule["resource_id"], sm["min"], sm["median"], sm["max"], picked[0][1], sm["kept"],
             sm["kept"] >= 3,
             f"P10/trung vị/P90 của {sm['kept']} sản phẩm trong công bố (bỏ {sm['dropped']} giá lệch > 4 lần trung vị)",
             Jsonb(sources)),
        )
        s.prices.append({"resource_id": rule["resource_id"], "min": int(sm["min"]), "median": int(sm["median"]),
                         "max": int(sm["max"]), "kept": sm["kept"], "dropped": sm["dropped"]})
    for p in cfg["provisional_prices"]:
        cur.execute(
            f"""INSERT INTO {schema}.prices (price_table_id, resource_id, min, median, max, basis, document_id,
                  sample_size, verified, note) VALUES (%s,%s,%s,%s,%s,'provisional','handoff-provisional',0,false,%s)
                ON CONFLICT (price_table_id, resource_id) DO NOTHING""",
            (table["id"], p["resource_id"], p["min"], p["median"], p["max"], p["note"]),
        )
        if cur.rowcount:
            s.provisional.append(p["resource_id"])
    s.missing_resources = [m[0] for m in cur.execute(
        f"""SELECT DISTINCT nr.resource_id FROM {schema}.norm_resources nr
            JOIN {schema}.works w ON w.norm_code = nr.norm_code
            WHERE NOT EXISTS (
                SELECT 1 FROM {schema}.prices p
                JOIN {schema}.price_tables t ON t.id = p.price_table_id
                WHERE p.resource_id = nr.resource_id AND t.region = %s
                  AND (t.as_of, t.period) <= (%s::date, %s)
            )
            ORDER BY 1""",
        (table["region"], table["as_of"], table["period"]),
    ).fetchall()]
    return s
