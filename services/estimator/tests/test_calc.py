"""Test vàng: khoá công thức tiền. Đổi công thức thì phải sửa số ở đây có chủ ý."""

from datetime import date
from decimal import Decimal

import pytest

from estimator.catalog import Catalog
from estimator.config import REPO_ROOT
from estimator.engine import EstimateError, calculate
from estimator.models import CalcItem, CalcRequest, PriceOverride

CATALOG = Catalog(REPO_ROOT / "data")
TODAY = date(2026, 6, 1)


def calc(items, **kw):
    return calculate(CalcRequest(items=items, **kw), CATALOG, TODAY, 180)


def test_golden_floor_tile_10m2_median():
    res = calc([CalcItem(room="Phòng khách", surface="floor", work="tile", quantity=Decimal(10))])
    line = res.lines[0]
    assert line.norm_code == "AK.51240"
    costs = {r.id: r.cost.median for r in line.resources}
    assert costs == {
        "tile": 2_626_000,          # 10 × 1.01 m2 × 260.000
        "mortar_bed": 275_000,      # 10 × 0.025 m3 × 1.100.000
        "cement_pc40": 13_600,
        "cement_white": 6_720,
        "labor_finish_4_0": 714_000,
        "tile_cutter": 60_000,
        "other_material": 14_607,   # 0.5% × 2.921.320
    }
    t = res.totals
    assert t.direct.median == 3_709_927
    assert t.overhead.median == 370_993
    assert t.profit.median == 326_474
    assert t.pre_tax.median == 4_407_394
    assert t.vat.median == 440_739
    assert t.total.median == 4_848_133


def test_range_is_ordered():
    res = calc([CalcItem(room="P1", surface="wall", work="paint", quantity=Decimal("25.5"))])
    t = res.totals.total
    assert t.min < t.median < t.max


def test_decimal_quantity_not_rounded():
    res = calc([CalcItem(room="P1", surface="floor", work="tile", quantity=Decimal("12.5"))])
    tile = next(r for r in res.lines[0].resources if r.id == "tile")
    assert tile.quantity == "12.625"


def test_override_price_is_used_and_marked():
    res = calc(
        [
            CalcItem(
                room="P1",
                surface="floor",
                work="tile",
                quantity=Decimal(10),
                price_overrides={
                    "tile": PriceOverride(
                        min=Decimal(300000), median=Decimal(300000), max=Decimal(300000),
                        reason="Gạch Viglacera 60x60 khách chọn",
                    )
                },
            )
        ]
    )
    tile = next(r for r in res.lines[0].resources if r.id == "tile")
    assert tile.overridden and tile.cost.median == 3_030_000
    assert tile.price_source.startswith("Thợ ghi đè")


def test_stale_and_unverified_warnings():
    res = calculate(
        CalcRequest(items=[CalcItem(room="P", surface="ceiling", work="paint", quantity=Decimal(1))]),
        CATALOG, date(2027, 1, 1), 180,
    )
    assert res.stale_prices
    assert any("chưa được xác minh" in w for w in res.warnings)


def test_unknown_work_raises():
    with pytest.raises(EstimateError):
        calc([CalcItem(room="P", surface="floor", work="marble", quantity=Decimal(1))])
