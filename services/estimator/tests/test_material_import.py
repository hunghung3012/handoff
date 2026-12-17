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
