"""C2 [1.2, 1.3]: kiểm bộ TT38 và cách ghép giá không cần PostgreSQL."""

import json
from datetime import date
from decimal import Decimal

import pytest

from estimator.catalog import Catalog, Norm, NormResource, PriceOrigin, PriceTable
from estimator.catalog_import.run import load_config
from estimator.catalog_import.tt38 import TABLE_IDS, WORKS_FILE, load_tt38, validate_tt38
from estimator.engine import calculate
from estimator.models import CalcItem, CalcRequest


def test_tt38_input():
    """C2 [1.2]: kiểm bộ đầy đủ, kể cả giá 0 đã gộp trong bộ đèn."""
    data = load_tt38()
    validate_tt38(data, load_config())
    assert len(data["resources"]) == 412
    assert len(data["groups"]) == 12
    assert sum(w["common_rank"] is not None for w in data["works"]) == 42
    assert {n["code"] for n in data["norms"] if n["code"].startswith("AK.23")} == {
        "AK.23110", "AK.23210",
    }
    resources = {r["id"]: r for r in data["resources"]}
    assert resources["chao-chup-3f2e2b"]["prices"]["ha-noi"]["median"] == "0"
    assert resources["aptomat"]["prices"]["ho-chi-minh"]["from"] == "da-nang"


@pytest.mark.parametrize(("change", "message"), [
    (lambda d: d["works"].pop(), "668 việc"),
    (lambda d: d["norms"].pop(), "Mã định mức"),
    (lambda d: d["resources"].pop(), "Thiếu tài nguyên"),
    (lambda d: d["norms"][0]["resources"].clear(), "Thiếu tài nguyên"),
    (lambda d: d["price_tables"].pop(), "ba bảng giá"),
    (lambda d: d["resources"][0]["prices"].pop("ha-noi"), "Thiếu giá.*ha-noi"),
    (lambda d: d["resources"][0]["prices"]["da-nang"].pop("min"), "sai giá.*da-nang"),
    (lambda d: d["resources"][0]["prices"]["da-nang"].update(max="-1"), "Khoảng giá"),
    (lambda d: d["resources"][0]["prices"]["ho-chi-minh"].pop("from"), "Sai nguồn"),
    (lambda d: d["resources"][0]["prices"]["ha-noi"].update(basis="x"), "Sai nguồn"),
    (lambda d: d["resources"][0].update(category_id="x"), "Sai nhóm"),
    (lambda d: d["resources"].append(d["resources"][0]), "Trùng mã"),
])
def test_invalid_tt38(change, message):
    """C2 [1.2]: lỗi ở một dòng phải chặn cả bộ."""
    data = load_tt38()
    change(data)
    with pytest.raises(ValueError, match=message):
        validate_tt38(data, load_config())


def test_tt38_requires_legacy_work_codes():
    """C2 [1.2]: không để một trong tám khóa cũ trỏ nhầm mã đã bỏ."""
    cfg = load_config()
    cfg["works"][0]["norm_code"] = "AK.23000110"
    with pytest.raises(ValueError, match="công việc cũ"):
        validate_tt38(load_tt38(), cfg)


def test_price_table_keeps_latest_per_resource_and_region():
    """C2 [1.3]: chỉ lấy nguồn và cờ giá tạm của dòng được dùng."""
    def table(region, quarter, amounts, provisional):
        period = f"2026Q{quarter}"
        return PriceTable(
            region, period, date(2026, 3 * quarter, 1), period, True,
            {rid: dict.fromkeys(("min", "median", "max"), Decimal(v)) for rid, v in amounts.items()},
            provisional,
            {rid: PriceOrigin(period, "provisional" if rid in provisional else "published",
                              None, "", None if rid in provisional else period) for rid in amounts},
        )

    cat = Catalog()
    old = table("ha-noi", 1, {"a": 10, "b": 20, "c": 30}, {"a": "cũ", "b": "tạm"})
    new = table("ha-noi", 3, {"a": 11}, {})
    cat.price_tables = [new, table("da-nang", 4, {"b": 99}, {}), old, table("ha-noi", 2, {"c": 31}, {})]
    latest = cat.price_table("ha-noi", None)
    assert latest.period == "2026Q3"
    assert {r: p["median"] for r, p in latest.prices.items()} == {"a": 11, "b": 20, "c": 31}
    assert latest.provisional == {"b": "tạm"}
    assert latest.origins["b"].period == "2026Q1"
    assert latest.origins["c"].period == "2026Q2"
    assert cat.price_table("ha-noi", "2026Q2").prices["a"]["median"] == 10
    assert cat.price_table("ha-noi", "2026Q4") is None
    assert cat.price_table("da-nang", None).prices["b"]["median"] == 99
    assert set(new.prices) == {"a"}


def test_tt38_common_surface_totals():
    """C2 [1.2]: so tiền trực tiếp của các việc hay làm có bề mặt trên cả ba bảng."""
    data = load_tt38()
    expected = json.loads(WORKS_FILE.with_name("expected-totals.json").read_text(encoding="utf-8"))
    resources = {r["id"]: r for r in data["resources"]}
    catalog = Catalog()
    for n in data["norms"]:
        lines = tuple(NormResource(r["id"], resources[r["id"]]["kind"], r["unit"], Decimal(r["coef"]))
                      for r in n["resources"])
        catalog.norms[n["code"]] = Norm(n["code"], n["name"], n["unit"], False, lines,
                                        Decimal(n["other_material_pct"]), Decimal(n["other_machine_pct"]))
    items = [
        CalcItem(room="P", surface=w["surfaces"][0], work=w["code"], norm_code=w["code"],
                 quantity=Decimal(100 if w["code"] in expected["factor_100"] else 1))
        for w in data["works"] if w["common_rank"] and w["surfaces"]
    ]
    assert len(items) >= 20
    for t in data["price_tables"]:
        region = t["region"]
        prices = {rid: {k: Decimal(r["prices"][region][k]) for k in ("min", "median", "max")}
                  for rid, r in resources.items()}
        catalog.price_tables.append(PriceTable(
            region, t["period"], date.fromisoformat(t["as_of"]), TABLE_IDS[region], True, prices,
        ))
        result = calculate(CalcRequest(region=region, items=items), catalog, date(2026, 12, 24), 180)
        for line in result.lines:
            target = Decimal(expected["totals"][line.norm_code][region])
            assert abs(line.direct_cost.median - target) <= 3, (region, line.norm_code)
