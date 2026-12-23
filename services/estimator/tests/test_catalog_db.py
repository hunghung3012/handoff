"""Catalog thật trong Postgres (CATALOG_SOURCE=db, đã nạp tt38 và prices cho C1)."""

from datetime import date
from decimal import Decimal

import pytest

from estimator.config import Settings

S = Settings()
pytestmark = pytest.mark.skipif(S.catalog_source != "db" or not S.database_url, reason="cần CATALOG_SOURCE=db")


@pytest.fixture(scope="module")
def catalog():
    from estimator.catalog import Catalog
    from estimator.db import connect

    with connect(S.database_url) as conn:
        return Catalog.from_db(conn, S.catalog_schema)


def test_tt38_tile_norm_coefficients(catalog):
    """C2 [1.2]: AK.51280 giữ hệ số, nhân công chuyển sang nhóm 3."""
    n = catalog.norms["AK.51280"]
    coef = {r.id: r.coef for r in n.resources}
    assert coef["tile_floor"] == Decimal("1.01")
    assert coef["vua-lot"] == Decimal("0.025")
    assert coef["nhan-cong-nhom-3"] == Decimal("0.14")
    assert catalog.surface_map["floor:tile"] == "AK.51280"


def test_hanoi_2026q3_prices_from_published_doc(catalog):
    """C2 [1.2]: kiểm giá xi măng theo kg và nguồn giá nhân công thay cho giá tạm."""
    t = catalog.price_table("ha-noi", "2026Q3")
    assert t.period == "2026Q3" and "03.02/2026/CBGVL-SXD" in t.source
    assert t.prices["xi-mang"]["median"] == Decimal("1385.185")
    assert t.origins["xi-mang"].basis == "published"
    assert t.prices["nhan-cong-nhom-3"]["median"] == Decimal(443000)
    assert t.origins["nhan-cong-nhom-3"].doc_no == "2036/QĐ-SXD"
    assert "nhan-cong-nhom-3" not in t.provisional


def test_calc_with_real_catalog_warns_only_for_provisional(catalog):
    """C2 [1.2]: giá thật không cảnh báo tạm, giá tạm cũ vẫn phải cảnh báo."""
    from copy import copy
    from dataclasses import replace

    from estimator.engine import calculate
    from estimator.models import CalcItem, CalcRequest

    req = CalcRequest(region="ha-noi", period="2026Q3", items=[
        CalcItem(room="P", surface="floor", work="tile", quantity=Decimal(10)),
    ])
    res = calculate(req, catalog, date(2026, 12, 12), 180)
    assert res.period == "2026Q3" and res.totals.total.median > 0
    assert not any("Đơn giá tạm" in w for w in res.warnings)
    assert res.lines[0].label.startswith("Lát nền gạch")

    legacy = copy(catalog)
    legacy.price_tables = [replace(catalog.price_table(req.region, req.period),
                                   provisional={"nhan-cong-nhom-3": "chưa có công bố"})]
    res = calculate(req, legacy, date(2026, 12, 12), 180)
    assert "Đơn giá tạm (1 vật tư): Nhân công nhóm 3" in res.warnings


def test_materials_from_published_prices(catalog):
    # C1: danh mục vật liệu dựng từ công bố 03.02/2026 (lệnh import materials).
    cats = catalog.material_categories
    assert cats["gach-lat-nen"].resource_id == "tile_floor" and cats["keo-dan-gach"].resource_id is None
    tiles = [m for m in catalog.materials.values() if m.category_id == "gach-lat-nen"]
    assert len(tiles) >= 10 and any(m.verified for m in tiles)
    # Tấm thạch cao 1220x2440 công bố theo tấm → đ/m².
    board = next(m for m in catalog.materials.values() if m.category_id == "tam-thach-cao" and "UltraLight" in m.name)
    assert board.source_unit == "Tấm" and round(board.unit_price) == round(board.source_price / Decimal("2.9768"))
    assert "03.02/2026/CBGVL-SXD" in catalog.source_label(board)
    # Sơn bán theo kg không chọn được cho định mức tính lít.
    assert any(m.unit_price is None for m in catalog.materials.values() if m.category_id == "son-noi-that")


def test_published_prices_three_cities(catalog):
    """C1 [3.1-3.3]: 3 thành phố đều có danh mục, lọc theo khu vực không lẫn nhau."""
    for region, doc in (("da-nang", "23514/SXD-QLCL"), ("ha-noi", "03.02/2026/CBGVL-SXD"), ("ho-chi-minh", "44729/TB-SXD-KTVLXD")):
        ids = catalog.region_documents(region)
        mats = [m for m in catalog.materials.values() if m.document_id in ids]
        assert len(mats) > 2500 and catalog.published_document(region)["doc_no"] == doc
        assert all(m.unit_price is None or m.unit_price > 0 for m in mats)
        for cid in ("day-dien", "ong-nuoc", "den", "thep", "gach-lat-nen", "son-noi-that"):
            assert any(m.category_id == cid for m in mats), (region, cid)
