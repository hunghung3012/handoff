"""C1: API danh mục vật liệu + tính dự toán với vật liệu đã chọn (catalog mẫu data/materials/sample.json)."""

from decimal import Decimal

from fastapi.testclient import TestClient

from estimator.main import app

client = TestClient(app)
FLOOR = {"room": "P1", "surface": "floor", "work": "tile", "quantity": "10"}


def calc(**item):
    return client.post("/quote/calc", json={"items": [{**FLOOR, **item}]})


def test_categories_have_filters_and_group_price():
    items = {c["id"]: c for c in client.get("/catalog/material-categories").json()["items"]}
    tile = items["gach-lat-nen"]
    assert tile["resource_id"] == "tile" and tile["count"] == 3 and tile["selectable_count"] == 3
    assert tile["brands"] == ["NPG Hưng Yên"] and tile["sizes"] == ["600x600 mm", "800x800 mm"]
    assert tile["price"] == {"min": 158000, "max": 352800}
    assert tile["group_price"] == {"min": 180000, "median": 260000, "max": 450000}
    assert items["keo-dan-gach"]["resource_id"] is None and items["keo-dan-gach"]["selectable_count"] == 0


def test_search_unaccented_filters_and_selectable():
    r = client.get("/catalog/materials", params={"q": "gach ceramic"}).json()
    assert [m["id"] for m in r["items"]] == ["gach-lat-nen:mau-600", "gach-lat-nen:mau-ttc"]  # đã kiểm chứng trước
    assert r["items"][0]["source"]["label"] == "Công bố giá MẪU, tr. 1" and r["items"][0]["vat_included"] is False
    r = client.get("/catalog/materials", params={"resource_id": "paint", "selectable": "true"}).json()
    assert [m["id"] for m in r["items"]] == ["son-noi-that:mau-a"]
    r = client.get("/catalog/materials", params={"category": "gach-lat-nen", "min": 200000, "max": 300000}).json()
    assert [m["id"] for m in r["items"]] == ["gach-lat-nen:mau-800"]
    paged = client.get("/catalog/materials", params={"limit": 2, "offset": 2}).json()
    assert paged["total"] == 6 and len(paged["items"]) == 2


def test_detail_has_document_and_group_price():
    d = client.get("/catalog/materials/gach-lat-nen:mau-ttc").json()
    assert d["verified"] is False and "giả định" in d["issues"][0]
    assert d["document"]["doc_no"] == "MẪU" and d["group_price"]["median"] == 260000
    assert client.get("/catalog/materials/khong-co").status_code == 404


def test_calc_uses_chosen_material_and_reports_diff_vs_median():
    base = calc().json()
    chosen = calc(materials={"tile": {"material_id": "gach-lat-nen:mau-600"}}).json()
    line = next(r for r in chosen["lines"][0]["resources"] if r["id"] == "tile")
    # 10 m² × 1,005 (hệ số định mức mẫu) gạch; giá sản phẩm thay cả 3 mức.
    assert line["unit_price"] == {"min": 158000, "median": 158000, "max": 158000}
    assert line["price_basis"] == "catalog"
    m = line["material"]
    assert m["name"] == "Gạch lát ceramic 60*60 cm" and m["source"] == "Công bố giá MẪU, tr. 1" and not m["custom"]
    assert m["group_unit_price"] == {"min": 180000, "median": 260000, "max": 450000}
    qty = float(line["quantity"])
    assert m["diff_vs_median"] == round(qty * (158000 - 260000))
    assert chosen["totals"]["total"]["median"] < base["totals"]["total"]["median"]
    assert not any("chưa kiểm chứng" in w for w in chosen["warnings"])


def test_calc_unverified_material_warns():
    r = calc(materials={"tile": {"material_id": "gach-lat-nen:mau-ttc"}}).json()
    assert any("chưa kiểm chứng" in w and "giả định" in w for w in r["warnings"])


def test_calc_custom_material_from_contractor():
    r = calc(materials={"tile": {"custom": {"id": "cm-1", "name": "Gạch Viglacera 60x60 đại lý", "brand": "Viglacera",
                                             "category_id": "gach-lat-nen", "unit": "m2", "unit_price": "210000",
                                             "note": "Báo giá đại lý Cầu Giấy"}}}).json()
    line = next(x for x in r["lines"][0]["resources"] if x["id"] == "tile")
    assert line["price_basis"] == "contractor" and line["price_note"] == "Báo giá đại lý Cầu Giấy"
    m = line["material"]
    assert m["custom"] and m["source"] == "Giá thợ nhập: Báo giá đại lý Cầu Giấy" and m["unit_price"] == 210000


def test_calc_rejects_wrong_group_unconvertible_unknown_and_conflict():
    wrong = calc(materials={"tile": {"material_id": "son-noi-that:mau-a"}})
    assert wrong.status_code == 422 and "thuộc nhóm 'Sơn phủ nội thất'" in wrong.json()["detail"]
    not_in_norm = calc(materials={"paint": {"material_id": "son-noi-that:mau-a"}})
    assert not_in_norm.status_code == 422 and "không dùng vật liệu" in not_in_norm.json()["detail"]
    paint = client.post("/quote/calc", json={"items": [{"room": "P", "surface": "wall", "work": "paint", "quantity": "5",
                                                         "materials": {"paint": {"material_id": "son-noi-that:mau-kg"}}}]})
    assert paint.status_code == 422 and "chưa quy đổi được" in paint.json()["detail"]
    assert calc(materials={"tile": {"material_id": "khong-co"}}).status_code == 422
    both = calc(materials={"tile": {"material_id": "gach-lat-nen:mau-600"}},
                price_overrides={"tile": {"min": 1, "median": 1, "max": 1, "reason": "x"}})
    assert both.status_code == 422 and "không cả hai" in both.json()["detail"]
    bad_custom_unit = calc(materials={"tile": {"custom": {"name": "x", "category_id": "gach-lat-nen", "unit": "viên",
                                                          "unit_price": "1000"}}})
    assert bad_custom_unit.status_code == 422 and "tính theo viên" in bad_custom_unit.json()["detail"]
    assert calc(materials={"tile": {}}).status_code == 422  # phải chọn đúng 1 cách


def test_calc_floor_tile_by_cutting_plan_when_room_dims_and_tile_size_known():
    """D3: phòng 4 × 3 m, gạch 60×60 → 35 viên = 12,6 m² (hao hụt 5%) thay 12 × hệ số định mức."""
    item = {"quantity": "12", "room_dims": {"length_m": "4", "width_m": "3"},
            "materials": {"tile": {"material_id": "gach-lat-nen:mau-600"}}}
    line = next(r for r in calc(**item).json()["lines"][0]["resources"] if r["id"] == "tile")
    assert line["quantity"] == "12.6"
    c = line["cutting"]
    assert (c["tiles"], c["full_tiles"], c["cut_tiles"], c["waste_pct"]) == (35, 30, 5, "5.0")
    assert c["norm_quantity"] == str((12 * Decimal(base_coef())).normalize()) and "35 viên" in c["note"]
    assert line["cost"]["median"] == round(Decimal("12.6") * 158000)

    # Không có kích thước phòng / chưa chọn gạch → giữ hệ số định mức.
    no_dims = next(r for r in calc(quantity="12", materials=item["materials"]).json()["lines"][0]["resources"] if r["id"] == "tile")
    assert no_dims["cutting"] is None and no_dims["quantity"] != "12.6"
    no_mat = next(r for r in calc(quantity="12", room_dims=item["room_dims"]).json()["lines"][0]["resources"] if r["id"] == "tile")
    assert no_mat["cutting"] is None


def base_coef() -> str:
    line = next(r for r in calc(quantity="1").json()["lines"][0]["resources"] if r["id"] == "tile")
    return line["quantity"]
