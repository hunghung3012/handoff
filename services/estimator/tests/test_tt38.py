"""C2 [1.2, 1.3]: kiểm bộ TT38 và cách ghép giá không cần PostgreSQL."""

import json
from copy import copy
from datetime import date
from decimal import Decimal
from unittest.mock import patch

import pytest
from fastapi.testclient import TestClient

from estimator import main, work_items
from estimator.catalog import Catalog, Norm, NormResource, PriceOrigin, PriceTable, WorkItem
from estimator.catalog_import.run import load_config
from estimator.catalog_import.tt38 import TABLE_IDS, WORKS_FILE, load_tt38, validate_tt38
from estimator.config import REPO_ROOT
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


@pytest.fixture(scope="module")
def tt38_catalog():
    """C2 [1.4]: nạp dữ liệu gốc trong bộ nhớ để kiểm engine thật không cần DB."""
    data = load_tt38()
    cfg = load_config()
    validate_tt38(data, cfg)
    resources = {r["id"]: r for r in data["resources"]}
    catalog = Catalog()
    catalog.resource_names = {rid: r["name"] for rid, r in resources.items()}
    catalog.resource_categories = {rid: r["category_id"] for rid, r in resources.items()}
    catalog.work_groups = {g["id"]: g["name"] for g in sorted(data["groups"], key=lambda g: g["sort"])}
    for w in data["works"]:
        catalog.work_items[w["code"]] = WorkItem(
            w["code"], w["label"], w["group"], w["kind"], w["unit"], tuple(w["surfaces"]),
            w["common_rank"], w["search"], w["note"],
        )
    for w in cfg["works"]:
        key = f"{w['surface']}:{w['work']}"
        catalog.surface_map[key] = w["norm_code"]
        catalog.work_labels[key] = w["label"]
    for n in data["norms"]:
        lines = tuple(NormResource(r["id"], resources[r["id"]]["kind"], r["unit"], Decimal(r["coef"]))
                      for r in n["resources"])
        catalog.norms[n["code"]] = Norm(n["code"], n["name"], n["unit"], True, lines,
                                        Decimal(n["other_material_pct"]), Decimal(n["other_machine_pct"]))
    for t in data["price_tables"]:
        region = t["region"]
        prices = {rid: {k: Decimal(r["prices"][region][k]) for k in ("min", "median", "max")}
                  for rid, r in resources.items()}
        origins = {}
        for rid, r in resources.items():
            p = r["prices"][region]
            origins[rid] = PriceOrigin(t["period"], p["basis"], p.get("from"), p["note"], None)
        catalog.price_tables.append(PriceTable(
            region, t["period"], date.fromisoformat(t["as_of"]), TABLE_IDS[region], True, prices, origins=origins,
        ))
    return catalog


@pytest.mark.parametrize("region", TABLE_IDS)
def test_tt38_all_totals(tt38_catalog, region):
    """C2 [1.4]: so 668 × 3 tổng trực tiếp với đơn vị gốc của bảng Excel."""
    expected = json.loads(WORKS_FILE.with_name("expected-totals.json").read_text(encoding="utf-8"))
    items = [
        CalcItem(room="P", surface=w.surfaces[0] if w.surfaces else "other", work=w.code,
                 quantity=Decimal(100 if w.code in expected["factor_100"] else 1))
        for w in tt38_catalog.work_items.values()
    ]
    result = calculate(CalcRequest(region=region, items=items), tt38_catalog, date(2026, 12, 24), 180)
    assert len(result.lines) == 668
    assert {line.norm_code for line in result.lines} == expected["totals"].keys()
    for line in result.lines:
        target = Decimal(expected["totals"][line.norm_code][region])
        assert abs(line.direct_cost.median - target) <= 3, (region, line.norm_code)
    assert not any("chưa đối chiếu" in warning for warning in result.warnings)
    for basis, label in (("borrowed", "Mượn giá"), ("estimated", "Ước tính"), ("nearest", "Cỡ gần nhất"),
                         ("computed", "Tính ra"), ("reference", "Tham khảo tỉnh khác")):
        names = {r.id: tt38_catalog.resource_names[r.id] for line in result.lines for r in line.resources
                 if r.price_basis == basis and r.kind in ("material", "machine", "labor")}
        warnings = [w for w in result.warnings if w.startswith(label)]
        assert len(warnings) == int(bool(names))
        if names:
            assert warnings[0] == (f"{label} ({len(names)} vật tư): " + ", ".join(list(names.values())[:5])
                                   + ("…" if len(names) > 5 else ""))
    borrowed = next(r for line in result.lines for r in line.resources if r.price_basis == "borrowed")
    assert borrowed.borrowed_from in ("Đà Nẵng", "Hà Nội", "TP Hồ Chí Minh")
    assert borrowed.borrowed_from in borrowed.price_source and borrowed.price_note


@pytest.fixture
def client(tt38_catalog):
    """C2 [1.4, 1.5]: cùng API FastAPI, chỉ thay nơi đọc catalog."""
    with patch.object(main, "get_catalog", return_value=tt38_catalog):
        yield TestClient(main.app)


def test_tt38_work_codes_other_and_overrides(client):
    """C2 [1.4]: khóa cũ, mã trực tiếp và norm_code dùng chung nhãn và giá."""
    floor = {"room": "P", "surface": "floor", "work": "tile", "quantity": "1"}
    other = {**floor, "surface": "other"}
    assert client.post("/quote/calc", json={"items": [other]}).status_code == 422
    items = [floor, {**floor, "work": "AK.51280"}, {**floor, "norm_code": "AK.51280"},
             {**other, "work": "BA.18202"}]
    lines = client.post("/quote/calc", json={"items": items}).json()["lines"]
    for line in lines[:3]:
        assert line["norm_code"] == "AK.51280" and line["label"].startswith("Lát nền gạch")
        assert line["direct_cost"] == lines[0]["direct_cost"]
    assert lines[3]["unit"] == "cái" and lines[3]["label"].startswith("Lắp đặt các aptomat")
    price = {"min": 500000, "median": 500000, "max": 500000, "reason": "Thợ xác nhận"}
    overrides = {"nhan-cong-nhom-3": price, "may-cat-gach-1-7kw": price}
    item = {**floor, "price_overrides": overrides}
    result = client.post("/quote/calc", json={"items": [item]}).json()
    changed = [r for r in result["lines"][0]["resources"] if r["overridden"]]
    assert {r["kind"] for r in changed} == {"labor", "machine"}
    assert all(r["price_basis"] == "contractor" and r["unit_price"]["median"] == 500000 for r in changed)
    overrides["missing"] = price
    assert client.post("/quote/calc", json={"items": [item]}).status_code == 422


def test_estimated_resources_after_override(client):
    """C2 [1.4]: gộp nhãn việc, bỏ riêng dòng thợ đã thay giá."""
    rid = "ngoi-1aa9d5"
    a = {"room": "P", "surface": "other", "work": "AK.11310", "quantity": "1"}
    b = {**a, "work": "AK.11320"}
    result = client.post("/quote/calc", json={"items": [a, a, b]}).json()
    resource = next(r for r in result["lines"][0]["resources"] if r["id"] == rid)
    estimated = [r for r in result["estimated_resources"] if r["id"] == rid]
    assert estimated == [{"id": rid, "name": "Ngói", "unit": "viên", "unit_price": resource["unit_price"]["median"],
                          "lines": [result["lines"][0]["label"], result["lines"][2]["label"]]}]
    a["price_overrides"] = {rid: {"min": 1, "median": 1, "max": 1, "reason": "Đã kiểm"}}
    after = client.post("/quote/calc", json={"items": [a, b]}).json()
    assert next(r for r in after["estimated_resources"] if r["id"] == rid)["lines"] == [result["lines"][2]["label"]]


def test_delta_summarizes_both_sides(client):
    """C2 [1.4]: phát sinh không lặp nguồn khi thêm và bớt hai vật tư ước tính khác nhau."""
    a = {"room": "P", "surface": "other", "work": "AK.11310", "quantity": "1"}
    b = {**a, "work": "AK.55210"}
    delta = client.post("/quote/delta", json={"add_items": [a], "remove_items": [b]}).json()
    full = client.post("/quote/calc", json={"items": [a, b]}).json()
    assert delta["warnings"] == full["warnings"]
    assert len([w for w in delta["warnings"] if w.startswith("Ước tính")]) == 1


def test_resource_group_shared_by_tile_sizes(tt38_catalog):
    """C2 [1.4]: gạch khác cỡ có cùng nhóm dù resource_id của nhóm khác mã."""
    catalog = copy(tt38_catalog)
    sample = Catalog(REPO_ROOT / "data")
    catalog.material_categories = sample.material_categories
    catalog.materials = sample.materials
    with patch.object(main, "get_catalog", return_value=catalog):
        api = TestClient(main.app)
        rid = "gach-dd6a8f"
        found = api.get("/catalog/materials", params={"resource_id": rid}).json()
        assert found["total"] == 3
        choice = {"material_id": "gach-lat-nen:mau-600"}
        item = {"room": "P", "surface": "floor", "work": "AK.51240", "quantity": "1", "materials": {rid: choice}}
        assert api.post("/quote/calc", json={"items": [item]}).status_code == 200
        choice["material_id"] = "son-noi-that:mau-a"
        assert api.post("/quote/calc", json={"items": [item]}).status_code == 422


def test_work_search_and_groups(client):
    """C2 [1.5]: tìm không dấu, xếp hạng, lọc và thống kê độc lập bộ lọc nhóm."""
    path = "/catalog/work-items"
    common = client.get(path, params={"common": True, "limit": 50}).json()
    assert common["total"] == 42 and common["region"] == "da-nang"
    assert [i["common_rank"] for i in common["items"]] == list(range(1, 43))
    assert len(common["groups"]) == 12 and common["groups"][0]["id"] == "pha-do"
    assert len(client.get("/catalog/works").json()["items"]) == 8
    for q in ("op tuong", "tường ốp", "aptomat"):
        found = client.get(path, params={"q": q}).json()
        assert found["total"] > 0
        if q == "aptomat":
            assert found["items"][0]["code"] == "BA.18202"
        else:
            # Tháo gạch ốp tường cũng khớp đủ từ, hạng 3 trước nhóm ốp mới.
            assert found["items"][0]["code"] == "SA.21272"
            assert any(i["code"] == "AK.31140" for i in found["items"])
    assert client.get(path, params={"q": "aptomat zzzz"}).json()["total"] == 0
    base = client.get(path, params={"kind": "repair"}).json()
    page = client.get(path, params={"kind": "repair", "group": "pha-do", "limit": 2, "offset": 1}).json()
    assert page["groups"] == base["groups"] and page["total"] == base["groups"][0]["count"]
    assert len(page["items"]) == 2 and all(i["kind"] == "repair" for i in page["items"])
    for params in ({"limit": 0}, {"offset": -1}, {"kind": "wrong"}, {"region": "x"}):
        assert client.get(path, params=params).status_code == 422
    assert client.get(path + "/missing").status_code == 404
    assert client.get(path + "/AK.51280?region=x").status_code == 422


def test_work_unit_price_cache_and_detail(client):
    """C2 [1.5]: tìm, phân trang và chi tiết chỉ tính một lượt mỗi vùng."""
    path = "/catalog/work-items"
    work_items._unit_lines.cache_clear()
    with patch.object(work_items, "calculate", wraps=calculate) as engine:
        for region in TABLE_IDS:
            found = client.get(path, params={"region": region, "q": "AK.51280"}).json()
            item = found["items"][0]
            assert item["code"] == "AK.51280" and item["surfaces"] == [{"surface": "floor", "work": "tile"}]
            detail = client.get(path + "/AK.51280", params={"region": region}).json()
            assert detail["resources"][0]["category_id"] == "gach-lat-nen"
            req = {"region": region, "items": [{"room": "P", "surface": "floor", "work": "tile", "quantity": "1"}]}
            line = client.post("/quote/calc", json=req).json()["lines"][0]
            assert item["unit_price"] == detail["unit_price"] == line["direct_cost"]["median"]
            assert client.get(path, params={"region": region, "offset": 30}).json()["total"] == 668
        assert engine.call_count == 3
    assert client.get(path + "/AK.11310").json()["has_estimated"]
    assert client.get(path + "/BA.18202").json()["surfaces"] == []
