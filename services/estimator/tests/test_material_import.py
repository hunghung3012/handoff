"""C1 (số 13): nhập vật liệu từ Excel / CSV / PDF theo mẫu, và đọc bảng thô cho AI."""

import base64
import io

from fastapi.testclient import TestClient
from openpyxl import Workbook, load_workbook
from reportlab.lib.pagesizes import A4
from reportlab.platypus import SimpleDocTemplate, Table

from estimator.main import app
from estimator.material_import import CategoryRef, extract_tables, norm_unit, parse_template

client = TestClient(app)
CATS = [CategoryRef(id="gach-lat-nen", name="Gạch lát nền", unit="m2"),
        CategoryRef(id="son-noi-that", name="Sơn phủ nội thất", unit="lít")]
HEAD = ["Tên vật liệu*", "Nhóm*", "Đơn vị", "Đơn giá (đồng)*", "Mã SP", "Hãng", "Quy cách", "Màu", "Xuất xứ",
        "Nhà cung cấp", "Ngày báo giá", "Ghi chú"]


def xlsx(rows: list[list], title: str = "Vật liệu") -> bytes:
    wb = Workbook()
    ws = wb.active
    ws.title = title
    for r in rows:
        ws.append(r)
    buf = io.BytesIO()
    wb.save(buf)
    return buf.getvalue()


def b64(data: bytes) -> str:
    return base64.b64encode(data).decode()


def test_norm_unit():
    assert norm_unit("m²") == norm_unit("M2") == norm_unit("mét vuông") == "m2"
    assert norm_unit("Lít") == norm_unit("l") == "lít"


def test_template_ok_with_price_formats_and_dates():
    data = xlsx([
        ["Báo giá đại lý Minh Phát"],  # dòng tiêu đề nằm dưới vài dòng chữ
        HEAD,
        ["Gạch 60x60 vân gỗ", "Gạch lát nền", "m²", 185000, "VG6601", "Viglacera", "600x600 mm", None, None, None, "15/12/2026", None],
        ["Sơn Dulux", "son-noi-that", "", "98.000", None, "Dulux", None, "Trắng", None, None, None, None],
        [None] * 12,
    ])
    r = parse_template("bao-gia.xlsx", data, CATS)
    assert r.errors == []
    assert [(x.row, x.name, x.category_id, x.unit, x.unit_price_vnd) for x in r.rows] == [
        (3, "Gạch 60x60 vân gỗ", "gach-lat-nen", "m2", 185000),
        (4, "Sơn Dulux", "son-noi-that", "lít", 98000),
    ]
    assert r.rows[0].quoted_at == "2026-12-15" and r.rows[0].code == "VG6601" and r.rows[1].color == "Trắng"


def test_template_errors_by_row_and_column_and_nothing_imported():
    data = xlsx([
        HEAD,
        ["Gạch A", "Gạch lát nền", "thùng", 100000],
        ["", "Gạch lát nền", None, 100000],
        ["Gạch B", "Đá ốp", None, "1tr2"],
        ["Gạch C", "Gạch lát nền", None, 120000.5, None, None, None, None, None, None, "32/13/2026"],
        ["Gạch D", "Gạch lát nền", None, 100000],
        ["gạch d", "Gạch lát nền", None, 110000],
    ])
    r = parse_template("x.xlsx", data, CATS)
    assert r.rows == []
    got = {(e.row, e.column) for e in r.errors}
    assert (2, "Đơn vị") in got
    assert (3, "Tên vật liệu") in got
    assert (4, "Nhóm") in got and (4, "Đơn giá (đồng)") in got
    assert (5, "Đơn giá (đồng)") in got and (5, "Ngày báo giá") in got
    assert any(e.row == 7 and "Trùng dòng 6" in e.message for e in r.errors)


def test_template_missing_header():
    r = parse_template("x.xlsx", xlsx([["Tên", "Giá"], ["A", 1]]), CATS)
    assert r.rows == [] and "tiêu đề" in r.errors[0].message


def test_csv_semicolon():
    text = ";".join(HEAD[:4]) + "\nGạch E;Gạch lát nền;m2;150.000\n"
    r = parse_template("a.csv", text.encode("utf-8-sig"), CATS)
    assert r.errors == [] and r.rows[0].unit_price_vnd == 150000


def _pdf_table(rows: list[list[str]]) -> bytes:
    from estimator.documents import _fonts  # font tiếng Việt nhúng

    buf = io.BytesIO()
    t = Table(rows)
    from reportlab.platypus import TableStyle
    t.setStyle(TableStyle([("FONT", (0, 0), (-1, -1), _fonts()), ("GRID", (0, 0), (-1, -1), 0.5, "black")]))
    SimpleDocTemplate(buf, pagesize=A4).build([t])
    return buf.getvalue()


def test_text_pdf_template():
    data = _pdf_table([HEAD[:4], ["Gạch F", "Gạch lát nền", "m2", "175.000"]])
    r = parse_template("bang-gia.pdf", data, CATS)
    assert r.kind == "pdf" and r.errors == []
    assert r.rows[0].name == "Gạch F" and r.rows[0].unit_price_vnd == 175000


def test_extract_raw_tables_for_ai_and_limits():
    t = extract_tables("a.xlsx", xlsx([["STT", "Tên hàng", "ĐG"], [1, "Gạch", "185k"]]))
    assert t.kind == "xlsx" and t.sheets[0].rows[1] == ["1", "Gạch", "185k"]
    many = extract_tables("b.xlsx", xlsx([[i, "x"] for i in range(400)]))
    assert many.truncated and sum(len(s.rows) for s in many.sheets) == 300
    assert many.sheets[0].row_numbers == list(range(1, 301))


def test_extract_preserves_source_row_numbers():
    """C6 [2]: dòng rỗng không vào bảng ghép cột nhưng vẫn tính khi định vị file gốc."""
    rows = [["Tên", "Giá"], ["", ""], ["Gạch", ""]]
    for filename, data in [
        ("a.xlsx", xlsx(rows)), ("a.csv", "Tên,Giá\n,\nGạch,\n".encode()), ("a.pdf", _pdf_table(rows)),
    ]:
        response = client.post("/materials/import/extract", json={"filename": filename, "file_b64": b64(data)})
        assert response.status_code == 200
        sheet = response.json()["sheets"][0]
        assert sheet["row_numbers"] == [1, 3] and len(sheet["rows"]) == 2


def test_api_template_parse_extract_and_bad_file():
    r = client.get("/materials/import/template")
    assert r.status_code == 200
    wb = load_workbook(io.BytesIO(r.content))
    assert wb.sheetnames == ["Vật liệu", "Nhóm vật liệu"]
    assert wb["Vật liệu"]["A1"].value == "Tên vật liệu*"
    # File mẫu tải về điền đúng → parse được ngay (2 dòng ví dụ).
    p = client.post("/materials/import/parse", json={"filename": "mau.xlsx", "file_b64": b64(r.content)})
    assert p.status_code == 200 and p.json()["errors"] == [] and len(p.json()["rows"]) == 2

    e = client.post("/materials/import/extract", json={"filename": "a.xlsx", "file_b64": b64(xlsx([["a", "b"]]))})
    assert e.status_code == 200 and e.json()["sheets"][0]["rows"] == [["a", "b"]]

    bad = client.post("/materials/import/parse", json={"filename": "a.docx", "file_b64": b64(b"hello")})
    assert bad.status_code == 422 and "Excel" in bad.json()["detail"]


def test_apply_ai_mapping_checks_every_price_source():
    from estimator.material_import import (
        ApplyRequest,
        CatalogPrice,
        Mapping,
        Patch,
        Sheet,
        Tables,
        amounts_in,
        apply_mapping,
    )

    assert {185000, 1200000} <= amounts_in("dòng 3 giá 185k, dòng 4 là 1,2 triệu") and 98000 in amounts_in("98.000đ")
    doc = Tables(kind="xlsx", sheets=[Sheet(name="BG", rows=[
        ["STT", "Tên hàng", "ĐVT", "Đơn giá"],
        ["1", "Gạch vân gỗ 60x60", "m2", "185.000"],
        ["2", "Sơn Dulux", "thùng", "1.250.000"],
        ["3", "Gạch chống trơn", "m2", ""],
        ["4", "Gạch thẻ", "m2", ""],
        ["5", "Gạch bông", "m2", ""],
        ["6", "Hàng tặng", "", ""],
    ])])
    catalog = {"gach-lat-nen:a": CatalogPrice(id="gach-lat-nen:a", category_id="gach-lat-nen", name="x", unit_price=200000)}
    req = ApplyRequest(
        document=doc,
        mappings=[Mapping(sheet="BG", first_row=2, columns={"name": 1, "unit": 2, "unit_price": 3}, category_id="gach-lat-nen")],
        patches=[
            Patch(ref="BG!R3", field="category_id", value="son-noi-that"),
            Patch(ref="BG!R4", field="unit_price_vnd", value=150000, price_source="user"),
            Patch(ref="BG!R3", field="unit_price_vnd", value=98000, price_source="user"),
            Patch(ref="BG!R5", field="unit_price_vnd", value=123456, price_source="user"),  # người dùng không nói số này
            Patch(ref="BG!R6", field="unit_price_vnd", value=1, price_source="catalog", catalog_material_id="gach-lat-nen:a"),
        ],
        excluded=["BG!R7"],
        user_texts=["Gạch chống trơn giá 150k nhé", "sơn 98k một lít"],
    )
    rows = {r.ref: r for r in apply_mapping(req, CATS, catalog).rows}
    assert set(rows) == {"BG!R2", "BG!R3", "BG!R4", "BG!R5", "BG!R6"}
    req2 = req.model_copy(update={"patches": [], "user_texts": []})
    b0 = {r.ref: r for r in apply_mapping(req2, CATS, catalog).rows}["BG!R3"]  # chưa ai báo giá theo lít → chặn
    assert not b0.ok and any("cần quy đổi giá" in i for i in b0.issues)
    a = rows["BG!R2"]
    assert a.ok and a.unit_price_vnd == 185000 and a.price_source == "document" and a.ai_filled == ["category_id"]
    b = rows["BG!R3"]  # sơn tính theo lít, file ghi thùng; người dùng báo giá theo lít → hết chặn, ghi lưu ý
    assert b.ok and b.unit_price_vnd == 98000 and b.price_source == "user" and "đồng/lít" in b.notes[0]
    c = rows["BG!R4"]
    assert c.ok and c.unit_price_vnd == 150000 and c.price_source == "user"
    d = rows["BG!R5"]
    assert not d.ok and d.unit_price_vnd is None and any("không thấy số này" in n for n in d.notes)
    e = rows["BG!R6"]  # giá Sở XD: lấy đúng giá công bố, không lấy số AI ghi
    assert e.ok and e.unit_price_vnd == 200000 and e.price_source == "catalog" and e.price_ref == "gach-lat-nen:a"


def test_api_apply():
    r = client.post("/materials/import/apply", json={
        "document": {"kind": "csv", "sheets": [{"name": "CSV", "rows": [["Gạch X", "99000"]]}]},
        "mappings": [{"sheet": "CSV", "first_row": 1, "columns": {"name": 0, "unit_price": 1}, "category_id": "gach-lat-nen"}],
    })
    assert r.status_code == 200
    assert r.json()["ok"] == 1 and r.json()["rows"][0]["unit"] == "m2"


def test_price_with_currency_suffix():
    """Báo giá đại lý hay ghi "185.000đ" / "VNĐ" / "₫": vẫn đọc ra số nguyên đồng (lỗi thấy khi chạy thật file A01)."""
    from estimator.material_import import _price

    assert [_price(x) for x in ["185.000đ", "185.000 VNĐ", "₫185,000", "2.150.000 đồng", "185000 vnd", "185k", "đ"]] == [
        185000, 185000, 185000, 2150000, 185000, None, None]


def test_apply_infers_category_from_name_when_ai_left_it_blank():
    """Tên chứa nguyên tên nhóm → gán nhóm đó, tô vàng + ghi chú; tên mơ hồ vẫn báo thiếu nhóm."""
    from estimator.material_import import ApplyRequest, apply_mapping

    cats = CATS + [CategoryRef(id="son-lot-noi-that", name="Sơn lót nội thất", unit="lít")]
    doc = {"kind": "xlsx", "sheets": [{"name": "BG", "rows": [["Tên", "Giá"], ["Gạch lát nền Prime 80x80", "275.000đ"],
                                                              ["Sơn lót nội thất Jotun", "52.000"], ["Gạch 30x60", "165.000"]]}]}
    req = ApplyRequest.model_validate({"document": doc, "mappings": [{"sheet": "BG", "first_row": 2,
                                                                       "columns": {"name": 0, "unit_price": 1}}]})
    rows = apply_mapping(req, cats, {}).rows
    assert [r.category_id for r in rows] == ["gach-lat-nen", "son-lot-noi-that", None]
    assert rows[0].ok and rows[0].unit_price_vnd == 275000 and "category_id" in rows[0].ai_filled
    assert "lấy theo tên vật liệu" in rows[0].notes[0]
    assert rows[2].issues == ["Chưa xác định được nhóm vật liệu"]
