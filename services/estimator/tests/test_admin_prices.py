"""J1: admin nạp công bố giá. Kiểm tra đầu vào chạy mọi máy; ghi thật chạy trên Postgres (schema tạm)."""

import base64
import uuid
from decimal import Decimal

import pytest
from fastapi.testclient import TestClient

from estimator.admin_prices import (
    ImportError_,
    PriceImportRequest,
    list_tables,
    parse_docs,
    run_import,
)
from estimator.catalog import Catalog
from estimator.catalog_import import run, tt38
from estimator.catalog_import.run import load_config
from estimator.config import get_settings
from estimator.main import app

PDF = base64.b64encode(b"%PDF-1.4 fake").decode()


def _req(**kw):
    base = {"region": "ha-noi", "period": "2026Q4", "as_of": "2026-12-31", "issuer": "Sở Xây dựng Hà Nội",
                "doc_no": "04/2026/CBGVL-SXD", "documents": [{"title": "Phụ lục 1", "pdf_b64": PDF}]}
    return PriceImportRequest.model_validate({**base, **kw})


def _row(name, unit, price, grp="Gạch lát nền"):
    return {"page": 1, "grp": grp, "name": name, "unit": unit, "standard": None, "spec": None,
            "manufacturer": "Viglacera", "origin": None, "price": Decimal(price) if price else None,
            "raw": [name, unit, str(price)]}


ROWS = [
    _row("Gạch lát ceramic 60x60", "m2", 160000),
    _row("Gạch lát granite 80x80", "m2", 280000),
    _row("Gạch lát porcelain 60x60", "m2", 220000),
    _row("Dòng không giá", "m2", None),
]


def fake_parse(_path):
    return iter(ROWS)


def test_parse_docs_ids_and_validation():
    docs = parse_docs(_req(), parse=fake_parse)
    assert [d.id for d in docs] == ["ha-noi-2026q4-1"] and len(docs[0].rows) == 4
    with pytest.raises(ImportError_, match="không phải PDF"):
        parse_docs(_req(documents=[{"title": "x", "pdf_b64": base64.b64encode(b"hello").decode()}]), parse=fake_parse)
    with pytest.raises(ImportError_, match="không đọc được dòng giá"):
        parse_docs(_req(), parse=lambda _p: iter([_row("x", "m2", None)]))
    with pytest.raises(ValueError):
        _req(period="Q4-2026")


def test_api_needs_db_catalog(monkeypatch):
    monkeypatch.setenv("CATALOG_SOURCE", "files")
    get_settings.cache_clear()
    try:
        r = TestClient(app).post("/admin/price-imports", json=_req().model_dump(mode="json"))
        assert r.status_code == 409
    finally:
        get_settings.cache_clear()


S = get_settings()
needs_db = pytest.mark.skipif(S.catalog_source != "db" or not S.database_url, reason="cần CATALOG_SOURCE=db")


@pytest.fixture
def temp_schema():
    from estimator.db import connect, migrate

    schema = f"t_{uuid.uuid4().hex[:10]}"
    conn = connect(S.database_url)
    migrate(conn, schema)
    yield conn, schema
    conn.rollback()
    conn.execute(f"DROP SCHEMA {schema} CASCADE")
    conn.commit()
    conn.close()


@needs_db
def test_dry_run_changes_nothing_then_apply_writes_table(temp_schema):
    conn, schema = temp_schema
    cfg = load_config()
    preview = run_import(conn, schema, cfg, _req(), parse=fake_parse)
    assert preview["applied"] is False and preview["table_id"] == "ha-noi-2026q4"
    tile = next(p for p in preview["prices"] if p["resource_id"] == "tile_floor")
    assert (tile["min"], tile["median"], tile["max"], tile["kept"]) == (172000, 220000, 268000, 3)
    assert preview["documents"] == [{"id": "ha-noi-2026q4-1", "title": "Phụ lục 1", "rows": 4, "priced": 3}]
    assert list_tables(conn, schema) == []  # xem trước: rollback

    done = run_import(conn, schema, cfg, _req(apply=True), parse=fake_parse)
    assert done["applied"] is True
    t = list_tables(conn, schema)
    assert t[0]["id"] == "ha-noi-2026q4" and t[0]["published"] >= 1 and t[0]["provisional"] >= 1


@pytest.fixture
def tt38_schema(temp_schema, monkeypatch):
    """C2 [1.2]: chạy CLI trên schema tạm, không ghi catalog đang dùng."""
    from estimator.db import connect

    conn, schema = temp_schema
    monkeypatch.setattr(run, "_conn", lambda: (connect(S.database_url), schema))
    cfg = load_config()
    with conn.transaction(), conn.cursor() as cur:
        run.upsert_documents(cur, schema, cfg)
        run.upsert_resources(cur, schema, cfg)
        cur.execute(f"""INSERT INTO {schema}.material_categories (id, name, resource_id, unit, sort)
                        VALUES ('xi-mang', 'Xi măng', 'cement_pcb30', 'kg', 1)""")
        cur.execute(f"""INSERT INTO {schema}.norms (code, document_id, name, unit, chapter)
                        VALUES ('AK.23000110', 'tt12-2021-pl2', 'Trát', 'm2', 'AK.23')""")
        cur.execute(f"""INSERT INTO {schema}.works (surface, work, norm_code, label)
                        VALUES ('floor', 'tile', 'AK.23000110', 'Cũ')""")
        cur.execute(f"""INSERT INTO {schema}.price_tables (id, region, period, as_of)
                        VALUES ('ha-noi-2026q3', 'ha-noi', '2026Q3', '2026-10-15')""")
        cur.execute(f"""INSERT INTO {schema}.prices (price_table_id, resource_id, min, median, max, basis, note)
                        VALUES ('ha-noi-2026q3', 'labor_4_0', 1, 1, 1, 'provisional', 'TT12')""")
    run.import_tt38()
    return conn, schema


@needs_db
def test_tt38_replaces_tt12_and_is_repeatable(tt38_schema):
    """C2 [1.2]: kiểm số dòng, liên kết C1, nhãn cũ, trang, nguồn và thứ tự."""
    conn, schema = tt38_schema
    counts = {"resources": 413, "norms": 668, "norm_resources": 2074, "works": 8,
              "work_groups": 12, "work_items": 668, "price_tables": 3, "prices": 1236}
    for attempt in range(2):
        if attempt:
            run.import_tt38()
        for table, count in counts.items():
            assert conn.execute(f"SELECT count(*) FROM {schema}.{table}").fetchone()[0] == count
    cat = Catalog.from_db(conn, schema)
    assert "AK.23000110" not in cat.norms and "AK.23110" in cat.norms
    assert all(n.verified for n in cat.norms.values())
    assert len(cat.work_items) == 668 and len(cat.work_groups) == 12
    assert "labor_4_0" not in cat.resource_names and "cement_pcb30" in cat.resource_names
    for work in load_config()["works"]:
        key = f"{work['surface']}:{work['work']}"
        assert cat.work_labels[key] == work["label"]
        assert cat.surface_map[key] == work["norm_code"]
    assert conn.execute(f"""SELECT w.surfaces, g.name, g.sort, w.common_rank, n.params->>'page'
                            FROM {schema}.work_items w JOIN {schema}.work_groups g ON g.id=w.grp
                            JOIN {schema}.norms n ON n.code=w.norm_code
                            WHERE w.norm_code='AK.51280'""").fetchone() == (["floor"], "Lát", 4, 16, "747")
    assert conn.execute(f"""SELECT p.borrowed_from, p.sample_size, d.region
                            FROM {schema}.prices p JOIN {schema}.documents d ON p.document_id=d.id
                            WHERE p.resource_id='aptomat' AND p.price_table_id='ho-chi-minh-2026m11'
                            AND p.basis='borrowed'""").fetchone() == ("da-nang", 1, "da-nang")
    assert conn.execute(f"SELECT category_id FROM {schema}.resources WHERE id='tile_floor'").fetchone()[0] == "gach-lat-nen"


@needs_db
def test_tt38_missing_price_rolls_back_documents_and_catalog(tt38_schema, monkeypatch):
    """C2 [1.2]: một giá thiếu phải hoàn tác cả tài liệu vừa upsert."""
    conn, schema = tt38_schema
    data = tt38.load_tt38()
    doc = data["documents"][0]
    original = doc["title"]
    doc["title"] = "Không được ghi"
    data["resources"][0]["prices"].pop("ha-noi")
    monkeypatch.setattr(tt38, "load_tt38", lambda: data)
    with pytest.raises(ValueError, match="Thiếu giá"):
        run.import_tt38()
    assert conn.execute(f"SELECT title FROM {schema}.documents WHERE id=%s", (doc["id"],)).fetchone()[0] == original
    assert conn.execute(f"SELECT count(*) FROM {schema}.prices").fetchone()[0] == 1236


@needs_db
def test_legacy_prices_keeps_tt38_and_j1_only_changes_one_region(tt38_schema, monkeypatch, tmp_path):
    """C2 [1.3]: nạp lại PDF Hà Nội, rồi nạp J1 một phần trên kỳ mới."""
    conn, schema = tt38_schema
    before = Catalog.from_db(conn, schema)
    cfg = load_config()
    pdf = tmp_path / "test.pdf"
    pdf.write_bytes(base64.b64decode(PDF))
    for doc in cfg["documents"]:
        if doc.get("file"):
            doc["file"] = str(pdf)
    monkeypatch.setattr(run, "load_config", lambda: cfg)
    monkeypatch.setattr(run, "pdf_rows", fake_parse)
    run.import_prices()
    after = Catalog.from_db(conn, schema)
    assert after.materials
    for region in tt38.TABLE_IDS:
        assert after.price_table(region, None) == before.price_table(region, None)
    with pytest.raises(ImportError_, match="TT38"):
        run_import(conn, schema, cfg, _req(period="2026Q3", apply=True), parse=fake_parse)
    summary = run_import(conn, schema, cfg, _req(apply=True), parse=fake_parse,
                         rebuild_materials=run.import_materials)
    assert summary["missing_resources"] == [] and summary["provisional"] == []
    latest = Catalog.from_db(conn, schema)
    for region in ("da-nang", "ho-chi-minh"):
        assert latest.price_table(region, None) == before.price_table(region, None)
    table = latest.price_table("ha-noi", None)
    assert table.prices["tile_floor"]["median"] == Decimal(220000)
    assert table.origins["tile_floor"].period == "2026Q4"
    assert table.origins["nhan-cong-nhom-3"].period == "2026Q3"
    assert table.prices["nhan-cong-nhom-3"]["median"] == Decimal(443000)
    assert latest.price_table("ha-noi", "2026Q3") == before.price_table("ha-noi", None)
