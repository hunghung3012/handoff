"""Phần nhập catalog không cần DB: đọc số giá trong PDF công bố, tóm tắt khoảng giá."""

from decimal import Decimal

import pytest

from estimator.catalog_import.parse import grade_of, parse_price, summarize


@pytest.mark.parametrize(
    ("raw", "expected"),
    [
        ("1,350,000", Decimal(1350000)),
        ("77.000", Decimal(77000)),
        ("7 ,963", Decimal(7963)),       # PDF chèn khoảng trắng
        ("1 0,800", Decimal(10800)),
        ("259764", Decimal(259764)),
        ("8%", None),
        ("", None),
        ("1.350,5", None),               # không phải giá đồng nguyên
    ],
)
def test_parse_price(raw, expected):
    assert parse_price(raw) == expected


def test_summarize_drops_unit_mistakes_and_uses_p10_p90():
    # 9 giá sơn theo lít + 1 giá ghi nhầm theo thùng 18 L (gấp ~18 lần) → bị loại.
    vals = [Decimal(v) for v in (80_000, 90_000, 100_000, 110_000, 120_000, 130_000, 140_000, 150_000, 160_000)]
    s = summarize([*vals, Decimal(1_908_000)])
    assert s["dropped"] == 1 and s["kept"] == 9
    assert (s["min"], s["median"], s["max"]) == (Decimal(88000), Decimal(120000), Decimal(152000))


def test_grade_of_handles_pandas_nan():
    assert grade_of(float("nan")) is None
    assert grade_of("3,5/7") == "3,5/7"
