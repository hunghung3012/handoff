"""Catalog thật trong Postgres (chỉ chạy khi CATALOG_SOURCE=db và đã nhập: catalog_import norms + prices)."""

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


def test_tt12_tile_norm_coefficients(catalog):
    # TT 12/2021 AK.51280: lát nền gạch viên ≤ 0,36 m² — gạch 1,01 m²; vữa lót 0,025 m³; nhân công 4,0/7 0,14 công.
    n = catalog.norms["AK.51280"]
    coef = {r.id: r.coef for r in n.resources}
    assert coef["tile_floor"] == Decimal("1.01")
    assert coef["mortar_bed"] == Decimal("0.025")
    assert coef["labor_4_0"] == Decimal("0.14")
    assert catalog.surface_map["floor:tile"] == "AK.51280"


def test_hanoi_2026q3_prices_from_published_doc(catalog):
    t = catalog.price_table("ha-noi", None)
    assert t.period == "2026Q3" and "03.02/2026/CBGVL-SXD" in t.source
    # Xi măng PCB30 công bố theo tấn → đồng/kg; trung vị 1.350.000 đ/tấn.
    assert t.prices["cement_pcb30"]["median"] == Decimal(1350)
    assert "cement_pcb30" not in t.provisional
    assert "labor_4_0" in t.provisional  # chờ QĐ 2036/QĐ-SXD


def test_calc_with_real_catalog_warns_provisional(catalog):
    from estimator.engine import calculate
    from estimator.models import CalcItem, CalcRequest

    res = calculate(
        CalcRequest(items=[CalcItem(room="P", surface="floor", work="tile", quantity=Decimal(10))]),
        catalog, date(2026, 12, 12), 180,
    )
    assert res.period == "2026Q3" and res.totals.total.median > 0
    assert any("Đơn giá tạm 'Nhân công bậc 4,0/7'" in w for w in res.warnings)
    assert res.lines[0].label.startswith("Lát nền gạch")
