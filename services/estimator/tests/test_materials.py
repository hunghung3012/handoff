"""C1: dựng danh mục vật liệu từ dòng công bố giá (hàm thuần, không DB). Ví dụ lấy từ công bố HN quý III/2026."""

from decimal import Decimal

from estimator.materials import (
    Category,
    PublishedRow,
    build_materials,
    convert,
    fold,
    parse_qty,
    parse_size,
    search,
    unit_of,
)

TILE = Category(id="gach-lat-nen", name="Gạch lát nền", unit="m2", sort=0, resource_id="tile_floor",
                match="gạch.*(lát|granite|porcelain|ceramic)", exclude="bê tông|block")
PAINT = Category(id="son-noi-that", name="Sơn phủ nội thất", unit="lít", sort=1, resource_id="paint_interior",
                 match="sơn.*nội thất", exclude="lót")
GYPSUM = Category(id="tam-thach-cao", name="Tấm thạch cao", unit="m2", sort=2, resource_id="gypsum_board_9mm",
                  match="tấm")


def row(i, name, unit, price, spec=None, maker=None, grp=None, page=1):
    return PublishedRow(id=i, document_id="hn-cbg-2026q3-pl1", page=page, grp=grp, name=name, unit=unit, spec=spec,
                        manufacturer=maker, price=Decimal(price))


def test_fold_and_units():
    assert fold("Gạch Lát  NỀN Đồng Tâm") == "gach lat nen dong tam"
    assert unit_of("Đồng/lít") == "lít" and unit_of("KG") == "kg" and unit_of("m 2") == "m2" and unit_of("Lit") == "lít"


def test_parse_size_and_qty():
    assert parse_size("Gạch lát ceramic 60*60 cm").label == "600x600 mm"
    assert parse_size(None, "Tấm 1220x2440x9mm").label == "1220x2440x9 mm"
    assert parse_size("Gạch Granite KT 600*1200mm").area_m2 == Decimal("0.72")
    assert parse_qty("Bao 40 Kg", "kg") == 40 and parse_qty("thùng 18L", "lít") == 18 and parse_qty("4.5 kg/lon", "lít") is None


def test_convert_per_piece_sheet_ton_container():
    # Gạch theo viên → ÷ diện tích viên.
    p, how, issues = convert(row(1, "Gạch bông 200x200", "viên", 20000), "m2")
    assert p == Decimal(500000) and "÷ 0,04 m²/viên" in how and not issues
    # Tấm thạch cao 1220x2440 → ÷ 2,9768 m².
    p, how, _ = convert(row(2, "Tấm tiêu chuẩn", "Tấm", 147000, spec="Tấm 1220x2440x9mm"), "m2")
    assert round(p) == 49382 and "1220x2440x9 mm" in how
    # Bột bả theo bao 40 kg → ÷ 40.
    p, how, _ = convert(row(3, "Bột bả", "Bao", 650000, spec="40 kg/bao"), "kg")
    assert p == Decimal(16250) and "÷ 40 kg/bao" in how
    # Đơn vị ghi kích thước (bảng gạch) → giả định đ/m², có cờ.
    p, _, issues = convert(row(4, "Gạch lát Ceramic", "600x600", 352800), "m2")
    assert p == Decimal(352800) and "giả định" in issues[0]
    # Sơn bán theo kg, định mức tính lít: không quy đổi (cần tỉ trọng), KHÔNG chia theo thùng 18L trong quy cách.
    p, _, issues = convert(row(5, "Sơn mịn nội thất", "Kg", 31000, spec="Thùng 18L"), "lít")
    assert p is None and "Không quy đổi" in issues[0]


def test_build_materials_flags_outliers_and_bucket_prices():
    rows = [
        row(10, "Sơn nội thất A", "Lít", 80000, maker="Nhà sản xuất"),
        row(11, "Sơn nội thất B", "Lít", 100000, maker="Sơn Nippec"),
        row(12, "Sơn nội thất C", "lít", 120000),
        # Ghi 'Lít' nhưng giá như cả thùng 18 L → chia 18, gắn cờ.
        row(13, "Sơn bóng nội thất cao cấp", "Lít", 3594000, spec="thùng 18L"),
        # Lệch quá xa, không có quy cách để giải thích → chỉ gắn cờ.
        row(14, "Sơn nội thất rẻ bất thường", "Lít", 9000),
        row(15, "Sơn lót nội thất", "Lít", 90000),  # nhóm khác (exclude 'lót')
    ]
    mats = {m.published_price_id: m for m in build_materials(rows, [PAINT])}
    assert set(mats) == {10, 11, 12, 13, 14}
    assert mats[10].brand is None and mats[11].brand == "Sơn Nippec" and mats[10].vat_included is False
    assert mats[13].unit_price == Decimal(199667) and not mats[13].verified and "đã chia 18" in mats[13].issues[0]
    assert not mats[14].verified and "thấp hơn 11 lần" in mats[14].issues[0]
    assert all(mats[i].verified for i in (10, 11, 12))


def test_material_id_is_stable_and_row_can_be_in_two_categories():
    wall = Category(id="gach-op-tuong", name="Gạch ốp tường", unit="m2", sort=3, resource_id="tile_wall", match="gạch.*ốp")
    r = row(20, "Gạch ốp lát porcelain 60*60 cm", "m2", 400000, grp="Gạch ốp lát")
    a = build_materials([r], [TILE, wall])
    b = build_materials([row(999, r.name, r.unit, r.price, grp=r.grp)], [TILE, wall])
    assert [m.category_id for m in a] == ["gach-lat-nen", "gach-op-tuong"]
    assert [m.id for m in a] == [m.id for m in b]  # id không phụ thuộc id tự tăng


def test_box_spec_mismatch_is_flagged():
    m = build_materials([row(30, "Gạch porcelain", "1000x100 0", 930000, spec="(Hộp=02 viên=2m2)")], [TILE])[0]
    assert not m.verified and any("lệch với quy cách hộp" in i for i in m.issues)


def test_search_unaccented_filters_and_order():
    mats = build_materials([
        row(40, "Gạch lát ceramic 60*60 cm", "m2", 158000, maker="NPG Hưng Yên"),
        row(41, "Gạch Granite KT 80*80cm", "m2", 285000),
        row(42, "Gạch lát Ceramic in KTS", "600x600", 352800),
        row(43, "Tấm chịu ẩm 9mm", "Tấm", 147000, spec="Tấm 1220x2440x9mm"),
    ], [TILE, GYPSUM])
    assert [m.published_price_id for m in search(mats, q="gach ceramic")] == [40, 42]  # đã kiểm chứng trước
    assert [m.published_price_id for m in search(mats, category_id="gach-lat-nen", size="600x600 mm")] == [40, 42]
    assert [m.published_price_id for m in search(mats, brand="npg hung yen")] == [40]
    assert [m.published_price_id for m in search(mats, price_min=Decimal(200000), category_id="gach-lat-nen")] == [41, 42]
    assert [m.published_price_id for m in search(mats, q="chiu am")] == [43]


def test_keep_unit_categories_view_only_rows():
    """C1 [3.1]: nhóm giữ đơn vị công bố: mỗi dòng 1 nhóm, không so trung vị, bỏ dòng thiếu đơn vị / giá 0."""
    wire = Category(id="day-dien", name="Dây điện", unit="m", sort=5, match="cáp|cv", keep_unit=True)
    rest = Category(id="khac", name="Khác", unit="cái", sort=6, match=".", keep_unit=True)
    rows = [
        row(1, "CV 1x2,5", "đ/m", 13000), row(2, "Cáp CXV 3x240", "đ/m", 4_700_000),
        row(3, "Van gì đó", "ì:", 5000), row(4, "Đồng hồ nước", "cái", 0), row(5, "Đồng hồ nước DN15", "đ/cái", 450_000),
        row(6, "Gạch lát ceramic 60x60 cm", "m2", 200_000), row(7, "Kính cường lực", "đ/m2", 350),  # số "350" không phải giá
    ]
    out = build_materials(rows, [TILE, wire, rest])
    got = {m.name: (m.category_id, m.unit, int(m.unit_price), m.verified) for m in out}
    assert got == {
        "CV 1x2,5": ("day-dien", "m", 13000, True), "Cáp CXV 3x240": ("day-dien", "m", 4_700_000, True),
        "Đồng hồ nước DN15": ("khac", "cái", 450_000, True), "Gạch lát ceramic 60x60 cm": ("gach-lat-nen", "m2", 200_000, True),
    }


def test_source_ref_and_unit_fixed():
    """C1 [3.1]: dòng từ Excel giữ vị trí nguồn; đơn vị phải đọc lại thì chưa kiểm chứng."""
    from dataclasses import replace

    r = replace(row(1, "Gạch lát granite 80x80 cm", "đ/m2", 399_000), ref="PHỤ LỤC 1 dòng 360", unit_fixed=True)
    m, = build_materials([r], [TILE])
    assert m.page is None and m.source_ref == "PHỤ LỤC 1 dòng 360"
    assert not m.verified and "lệch" in m.issues[0]


def test_search_filters_documents():
    rows = [row(1, "Gạch lát ceramic 60x60 cm", "m2", 200_000)]
    mats = build_materials(rows, [TILE])
    assert len(search(mats, document_ids={"hn-cbg-2026q3-pl1"})) == 1 and search(mats, document_ids={"khác"}) == []
