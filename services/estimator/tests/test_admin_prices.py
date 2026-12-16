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
