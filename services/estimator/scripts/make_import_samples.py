"""C6 [1]: sinh bộ file mẫu thử Import vật liệu (nhóm T đúng mẫu, nhóm E báo lỗi, nhóm A cho AI).

Chạy: `cd services/estimator && uv run python scripts/make_import_samples.py`
"""

from __future__ import annotations

import argparse
import csv
import datetime as dt
import io
from collections.abc import Callable
from pathlib import Path

from openpyxl import Workbook
from reportlab.lib import colors
from reportlab.lib.pagesizes import A4
from reportlab.lib.units import mm
from reportlab.pdfgen import canvas
from reportlab.platypus import PageBreak, Paragraph, SimpleDocTemplate, Table, TableStyle

from estimator.documents import _fonts
from estimator.main import _import_categories

REPO_ROOT = Path(__file__).resolve().parents[3]
DEFAULT_OUT = REPO_ROOT / "data" / "samples" / "material-import"

STD_HEADERS = [
    "Tên vật liệu*",
    "Nhóm*",
    "Đơn vị",
    "Đơn giá (đồng)*",
    "Mã SP",
    "Hãng",
    "Quy cách",
    "Màu",
    "Xuất xứ",
    "Nhà cung cấp",
    "Ngày báo giá",
    "Ghi chú",
]

# 10 dòng chuẩn cho T01 và T08 (1 dòng / 1 nhóm vật liệu thật).
_BASE_T01_ROWS: list[list[object]] = [
    [
        "Gạch granite Viglacera 60x60 vân đá",
        "Gạch lát nền",
        "m2",
        185000,
        "VG-6001",
        "Viglacera",
        "600x600 mm",
        "Xám nhạt",
        "Việt Nam",
        "Đại lý Minh Phát",
        "15/12/2026",
        "Giá chưa VAT",
    ],
    [
        "Gạch ốp tường Prime 30x60 men bóng",
        "Gạch ốp tường",
        "m2",
        "185.000",
        "PR-3060",
        "Prime",
        "300x600 mm",
        "Trắng vân mây",
        "Việt Nam",
        "Đại lý Minh Phát",
        "2026-12-10",
        "",
    ],
    [
        "Sơn phủ nội thất Dulux EasyClean",
        "Sơn phủ nội thất",
        "lít",
        "1,350,000",
        "DL-EC18",
        "Dulux",
        "Thùng 18 lít (quy đơn giá lít)",
        "Trắng sứ",
        "Việt Nam",
        "Cửa hàng Sơn Hòa Bình",
        dt.date(2026, 12, 1),
        "Đã chia giá lít? Không, ví dụ giá lớn",
    ],
    [
        "Sơn lót nội thất Jotun Majestic Primer",
        "Sơn lót nội thất",
        "lít",
        95000,
        "JT-MP05",
        "Jotun",
        "Lon 5 lít",
        "Trắng",
        "Việt Nam",
        "Cửa hàng Sơn Hòa Bình",
        "15/12/2026",
        "",
    ],
    [
        "Sơn phủ ngoại thất Kova CT-04",
        "Sơn phủ ngoại thất",
        "lít",
        "142.000",
        "KV-CT04",
        "Kova",
        "Thùng 20 kg quy lít",
        "Kem nhạt",
        "Việt Nam",
        "Đại lý An Khang",
        "",
        "Chống thấm co giãn",
    ],
    [
        "Sơn lót ngoại thất Dulux Weathershield",
        "Sơn lót ngoại thất",
        "lít",
        118000,
        "DL-WS05",
        "Dulux",
        "Lon 5 lít",
        "Trắng",
        "Việt Nam",
        "Đại lý An Khang",
        "2026-12-10",
        "",
    ],
    [
        "Bột bả nội thất Jotun Interior Putty",
        "Bột bả nội thất",
        "kg",
        11500,
        "JT-PT40",
        "Jotun",
        "Bao 40 kg",
        "Trắng",
        "Việt Nam",
        "VLXD Thành Công",
        dt.date(2026, 12, 1),
        "",
    ],
    [
        "Tấm thạch cao Gyproc tiêu chuẩn 9mm",
        "Tấm thạch cao",
        "m2",
        68000,
        "GY-0900",
        "Gyproc",
        "1220x2440x9 mm",
        "Trắng",
        "Việt Nam",
        "Trần Vĩnh Tường HN",
        "",
        "Kèm khung tính riêng",
    ],
    [
        "Xi măng Hà Tiên đa dụng PCB40",
        "Xi măng",
        "kg",
        1900,
        "HT-PCB40",
        "Hà Tiên",
        "Bao 50 kg",
        "Xám",
        "Việt Nam",
        "VLXD Thành Công",
        "15/12/2026",
        "",
    ],
    [
        "Keo dán gạch Weber.tai fix",
        "Keo dán gạch",
        "kg",
        12500,
        "WB-FIX25",
        "Weber",
        "Bao 25 kg",
        "Xám",
        "Thái Lan",
        "Đại lý Minh Phát",
        "2026-12-10",
        "",
    ],
]


def _write_xlsx(path: Path, sheets: list[tuple[str, list[list[object]]]]) -> None:
    wb = Workbook()
    first = True
    for title, rows in sheets:
        ws = wb.active if first else wb.create_sheet(title)
        ws.title = title
        first = False
        for row in rows:
            ws.append(row)
    wb.save(path)


def _write_csv(path: Path, rows: list[list[object]], *, delimiter: str = ",", bom: bool = False) -> None:
    buf = io.StringIO()
    writer = csv.writer(buf, delimiter=delimiter, lineterminator="\n")
    writer.writerows(rows)
    encoding = "utf-8-sig" if bom else "utf-8"
    path.write_bytes(buf.getvalue().encode(encoding))


def _write_pdf_tables(path: Path, pages: list[list[list[str]]], col_widths: list[float]) -> None:
    font = _fonts()
    buf = io.BytesIO()
    doc = SimpleDocTemplate(buf, pagesize=A4, leftMargin=14 * mm, rightMargin=14 * mm, topMargin=14 * mm, bottomMargin=14 * mm)
    story: list[object] = []
    from reportlab.lib.styles import ParagraphStyle

    style = ParagraphStyle("tbl", fontName=font, fontSize=8.5, leading=11)
    for idx, rows in enumerate(pages):
        if idx > 0:
            story.append(PageBreak())
        data = [[Paragraph(str(cell), style) for cell in r] for r in rows]
        tbl = Table(data, colWidths=col_widths)
        tbl.setStyle(
            TableStyle(
                [
                    ("FONT", (0, 0), (-1, -1), font),
                    ("GRID", (0, 0), (-1, -1), 0.5, colors.black),
                    ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
                    ("TOPPADDING", (0, 0), (-1, -1), 4),
                    ("BOTTOMPADDING", (0, 0), (-1, -1), 4),
                ]
            )
        )
        story.append(tbl)
    doc.build(story)
    path.write_bytes(buf.getvalue())


def _ref_sheet_rows() -> list[list[object]]:
    return [["Nhóm", "Đơn vị", "Mã nhóm"], *[[c.name, c.unit, c.id] for c in _import_categories()]]


# ----------------------------------------------------------------------------- Nhóm T: Tài liệu theo mẫu
def t01_dung_mau_day_du(out: Path) -> Path:
    """C6 [1]: đủ 12 cột, 10 nhóm, trộn định dạng giá & ngày, kèm sheet Nhóm vật liệu."""
    p = out / "T01-dung-mau-day-du.xlsx"
    _write_xlsx(p, [("Vật liệu", [STD_HEADERS, *_BASE_T01_ROWS]), ("Nhóm vật liệu", _ref_sheet_rows())])
    return p


def t02_chi_cot_bat_buoc(out: Path) -> Path:
    """C6 [1]: chỉ 3 cột bắt buộc, không có cột Đơn vị."""
    p = out / "T02-chi-cot-bat-buoc.xlsx"
    rows = [
        ["Tên vật liệu*", "Nhóm*", "Đơn giá (đồng)*"],
        ["Gạch lát nền Đồng Tâm 80x80", "Gạch lát nền", 285000],
        ["Gạch ốp tường Viglacera 30x60", "Gạch ốp tường", 162000],
        ["Sơn nội thất Kova K871", "Sơn phủ nội thất", 112000],
        ["Tấm thạch cao Vĩnh Tường 9mm", "Tấm thạch cao", 71000],
        ["Xi măng Chinfon PCB40", "Xi măng", 1850],
    ]
    _write_xlsx(p, [("Vật liệu", rows)])
    return p


def t03_tieu_de_khac_ten(out: Path) -> Path:
    """C6 [1]: 3 dòng giới thiệu ở đầu, tiêu đề ở dòng 4 với alias, ĐVT viết đa dạng."""
    p = out / "T03-tieu-de-khac-ten.xlsx"
    rows: list[list[object]] = [
        ["CỬA HÀNG VẬT LIỆU XÂY DỰNG MINH PHÁT"],
        ["128 Nguyễn Trãi, Thanh Xuân, Hà Nội · ĐT: 0912.345.678"],
        ["BẢNG GIÁ THÁNG 12/2026"],
        ["Tên hàng", "Loại", "ĐVT", "Giá", "Mã hàng", "Thương hiệu", "Kích thước", "NCC"],
        ["Gạch porcelain Viglacera 60x60", "Gạch lát nền", "m²", 192000, "VG-P60", "Viglacera", "600x600 mm", "Minh Phát"],
        ["Gạch ốp Prime 30x60", "Gạch ốp tường", "M2", 158000, "PR-36", "Prime", "300x600 mm", "Minh Phát"],
        ["Sơn Dulux Inspire nội thất", "Sơn phủ nội thất", "lit", 105000, "DL-IN", "Dulux", "Thùng 5L", "Sơn Hòa Bình"],
        ["Sơn lót Jotun Majestic", "Sơn lót nội thất", "Lít", 96000, "JT-MJ", "Jotun", "Lon 5L", "Sơn Hòa Bình"],
        ["Bột bả Dulux nội thất", "Bột bả nội thất", "kg", 12000, "DL-BB", "Dulux", "Bao 40kg", "Thành Công"],
        ["Gạch granite Đồng Tâm 80x80", "Gạch lát nền", "m²", 295000, "DT-80", "Đồng Tâm", "800x800 mm", "Minh Phát"],
    ]
    _write_xlsx(p, [("Báo giá", rows)])
    return p


def t04_nhom_ghi_ma_hoac_khong_dau(out: Path) -> Path:
    """C6 [1]: cột Nhóm ghi mã, tên không dấu, chữ hoa."""
    p = out / "T04-nhom-ghi-ma-hoac-khong-dau.xlsx"
    rows: list[list[object]] = [
        STD_HEADERS,
        ["Sơn Dulux Ambiance 5in1", "son-noi-that", "lít", 145000, "DL-51", "Dulux", "5L", "Kem", "VN", "Hòa Bình", "15/12/2026", ""],
        ["Gạch lát sân Prime 50x50", "gach lat nen", "m2", 138000, "PR-50", "Prime", "500x500 mm", "Xám", "VN", "Minh Phát", "", ""],
        ["Xi măng Nghi Sơn PCB40", "XI MĂNG", "kg", 1950, "NS-40", "Nghi Sơn", "Bao 50 kg", "Xám", "VN", "Thành Công", "", ""],
        ["Keo dán gạch Cá Sấu Crocodile", "keo-dan-gach", "kg", 13500, "CR-20", "Crocodile", "Bao 20 kg", "Xám", "Thái Lan", "Minh Phát", "", ""],
        ["Tấm thạch cao Gyproc ẩm 9mm", "tam thach cao", "m2", 89000, "GY-MR", "Gyproc", "1220x2440 mm", "Xanh", "VN", "Vĩnh Tường", "", ""],
    ]
    _write_xlsx(p, [("Vật liệu", rows)])
    return p


def t05_csv_dau_phay(out: Path) -> Path:
    """C6 [1]: CSV UTF-8 BOM, dấu phẩy, giá nguyên không phân cách."""
    p = out / "T05-csv-dau-phay.csv"
    rows = [
        STD_HEADERS[:6],
        ["Gạch lát Viglacera 60x60", "Gạch lát nền", "m2", 185000, "VG-60", "Viglacera"],
        ["Gạch ốp Đồng Tâm 30x60", "Gạch ốp tường", "m2", 172000, "DT-36", "Đồng Tâm"],
        ["Sơn nội thất Jotun Essence", "Sơn phủ nội thất", "lít", 99000, "JT-ES", "Jotun"],
        ["Bột bả Kova nội thất", "Bột bả nội thất", "kg", 11000, "KV-BB", "Kova"],
        ["Xi măng Hoàng Thạch PCB30", "Xi măng", "kg", 1820, "HT-30", "Hoàng Thạch"],
    ]
    _write_csv(p, rows, delimiter=",", bom=True)
    return p


def t06_csv_cham_phay(out: Path) -> Path:
    """C6 [1]: CSV UTF-8 không BOM, dấu chấm phẩy, giá có dấu chấm, ngày 15/12/2026."""
    p = out / "T06-csv-cham-phay.csv"
    rows = [
        [*STD_HEADERS[:4], "Ngày báo giá"],
        ["Sơn phủ ngoại thất Dulux Weathershield", "Sơn phủ ngoại thất", "lít", "1.350.000", "15/12/2026"],
        ["Gạch lát nền Prime 80x80", "Gạch lát nền", "m2", "245.000", "15/12/2026"],
        ["Gạch ốp tường Viglacera 30x60", "Gạch ốp tường", "m2", "168.000", "15/12/2026"],
        ["Sơn lót ngoại thất Jotun", "Sơn lót ngoại thất", "lít", "128.000", "15/12/2026"],
        ["Keo dán gạch Weber", "Keo dán gạch", "kg", "14.500", "15/12/2026"],
    ]
    _write_csv(p, rows, delimiter=";", bom=False)
    return p


def t07_pdf_co_chu(out: Path) -> Path:
    """C6 [1]: PDF A4 1 trang, bảng lưới 4 cột chuẩn, 5 dòng tiếng Việt, giá 175.000."""
    p = out / "T07-pdf-co-chu.pdf"
    rows = [
        STD_HEADERS[:4],
        ["Gạch lát nền Viglacera 60x60", "Gạch lát nền", "m2", "175.000"],
        ["Gạch ốp tường Prime 30x60", "Gạch ốp tường", "m2", "165.000"],
        ["Sơn phủ nội thất Kova K5500", "Sơn phủ nội thất", "lít", "125.000"],
        ["Tấm thạch cao Gyproc 9mm", "Tấm thạch cao", "m2", "72.000"],
        ["Keo dán gạch Weber.tai fix", "Keo dán gạch", "kg", "12.500"],
    ]
    _write_pdf_tables(p, [rows], [66 * mm, 44 * mm, 24 * mm, 36 * mm])
    return p


def _price_num(v: object) -> int:
    return int(str(v).replace(".", "").replace(",", ""))


def t08_nhap_lai_doi_gia(out: Path) -> Path:
    """C6 [1]: cùng 10 dòng T01 (tên, nhóm, hãng, quy cách), giá +5% làm tròn nghìn, ngày 20/12/2026."""
    p = out / "T08-nhap-lai-doi-gia.xlsx"
    updated: list[list[object]] = []
    for row in _BASE_T01_ROWS:
        new_row = list(row)
        p_old = _price_num(row[3])
        p_new = round(p_old * 1.05 / 1000) * 1000
        new_row[3] = max(p_new, 1000)
        new_row[10] = "20/12/2026"
        updated.append(new_row)
    _write_xlsx(p, [("Vật liệu", [STD_HEADERS, *updated]), ("Nhóm vật liệu", _ref_sheet_rows())])
    return p


# ----------------------------------------------------------------------------- Nhóm E: Phải báo lỗi
def e01_thieu_cot_don_gia(out: Path) -> Path:
    """C6 [1]: bỏ cột Đơn giá (đồng)* → báo lỗi không thấy dòng tiêu đề đúng mẫu."""
    p = out / "E01-thieu-cot-don-gia.xlsx"
    rows = [
        ["Tên vật liệu*", "Nhóm*", "Đơn vị", "Hãng"],
        ["Gạch lát Viglacera 60x60", "Gạch lát nền", "m2", "Viglacera"],
        ["Gạch ốp Prime 30x60", "Gạch ốp tường", "m2", "Prime"],
        ["Sơn nội thất Dulux", "Sơn phủ nội thất", "lít", "Dulux"],
    ]
    _write_xlsx(p, [("Vật liệu", rows)])
    return p


def e02_loi_tung_dong(out: Path) -> Path:
    """C6 [1]: 10 dòng dữ liệu (file dòng 2–11), dòng 2–10 mỗi dòng 1 lỗi, dòng 11 đúng."""
    p = out / "E02-loi-tung-dong.xlsx"
    long_name = ("Gạch granite vân đá Viglacera cao cấp chống trầy xước " * 5)[:210]
    rows: list[list[object]] = [
        STD_HEADERS,
        ["", "Gạch lát nền", "m2", 185000, "", "Viglacera", "", "", "", "", "", ""],
        ["Ống nước PPR 25", "Ống nước PPR", "m", 45000, "", "Tiền Phong", "", "", "", "", "", ""],
        ["Sơn nội thất Dulux", "Sơn phủ nội thất", "thùng", 1250000, "", "Dulux", "", "", "", "", "", ""],
        ["Gạch Viglacera 60x60", "Gạch lát nền", "m2", "185k", "", "Viglacera", "", "", "", "", "", ""],
        ["Gạch Prime 60x60", "Gạch lát nền", "m2", -50000, "", "Prime", "", "", "", "", "", ""],
        ["Gạch Đồng Tâm 60x60", "Gạch lát nền", "m2", 12.5, "", "Đồng Tâm", "", "", "", "", "", ""],
        ["Sơn lót Kova", "Sơn lót nội thất", "lít", 85000, "", "Kova", "", "", "", "", "31/02/2026", ""],
        [long_name, "Gạch lát nền", "m2", 220000, "", "Viglacera", "", "", "", "", "", ""],
        ["Xi măng Hà Tiên PCB40", "", "kg", 1900, "", "Hà Tiên", "", "", "", "", "", ""],
        ["Keo dán gạch Weber", "Keo dán gạch", "kg", 12500, "", "Weber", "Bao 25 kg", "", "", "", "", "Dòng hợp lệ"],
    ]
    _write_xlsx(p, [("Vật liệu", rows)])
    return p


def e03_trung_dong(out: Path) -> Path:
    """C6 [1]: dòng 4 trùng dòng 2 (khác hoa thường / bỏ dấu và khác giá)."""
    p = out / "E03-trung-dong.xlsx"
    rows: list[list[object]] = [
        STD_HEADERS[:7],
        ["Gạch granite 60x60 vân đá", "Gạch lát nền", "m2", 185000, "VG-01", "Viglacera", "600x600 mm"],
        ["Sơn nội thất Jotun", "Sơn phủ nội thất", "lít", 98000, "JT-01", "Jotun", "Thùng 5L"],
        ["GACH GRANITE 60X60 VAN DA", "Gạch lát nền", "m2", 195000, "VG-01B", "viglacera", "600x600 mm"],
        ["Xi măng Hà Tiên PCB40", "Xi măng", "kg", 1900, "HT-40", "Hà Tiên", "Bao 50 kg"],
    ]
    _write_xlsx(p, [("Vật liệu", rows)])
    return p


def e04_chi_co_tieu_de(out: Path) -> Path:
    """C6 [1]: chỉ dòng tiêu đề chuẩn, không có dữ liệu."""
    p = out / "E04-chi-co-tieu-de.xlsx"
    _write_xlsx(p, [("Vật liệu", [STD_HEADERS])])
    return p


def e05_qua_300_dong(out: Path) -> Path:
    """C6 [1]: tiêu đề chuẩn + 300 dòng dữ liệu (tổng 301 dòng có chữ, vượt 300)."""
    p = out / "E05-qua-300-dong.xlsx"
    rows: list[list[object]] = [STD_HEADERS[:4]]
    for i in range(1, 301):
        rows.append([f"Gạch lát nền mẫu số {i:03d}", "Gạch lát nền", "m2", 150000 + i * 100])
    _write_xlsx(p, [("Vật liệu", rows)])
    return p


def e06_excel_cu(out: Path) -> Path:
    """C6 [1]: file .xls (Excel 97-2003 chưa hỗ trợ)."""
    p = out / "E06-excel-cu.xls"
    p.write_bytes(b"\xd0\xcf\x11\xe0\xa1\xb1\x1a\xe1" + b"\x00" * 504)
    return p


def e07_sai_loai_file(out: Path) -> Path:
    """C6 [1]: đuôi .docx không hỗ trợ."""
    p = out / "E07-sai-loai-file.docx"
    p.write_bytes(b"PK\x03\x04fake-docx-material-import-sample")
    return p


def e08_pdf_scan_khong_chu(out: Path) -> Path:
    """C6 [1]: PDF chỉ có hình vẽ bảng (không có chữ)."""
    p = out / "E08-pdf-scan-khong-chu.pdf"
    buf = io.BytesIO()
    c = canvas.Canvas(buf, pagesize=A4)
    c.setFillColorRGB(0.85, 0.85, 0.85)
    c.rect(40, 740, 515, 28, fill=1, stroke=1)
    c.setFillColorRGB(0.96, 0.96, 0.96)
    for row in range(6):
        y = 710 - row * 28
        c.rect(40, y, 515, 28, fill=1, stroke=1)
    c.showPage()
    c.save()
    p.write_bytes(buf.getvalue())
    return p


def e09_pdf_qua_10_trang(out: Path) -> Path:
    """C6 [1]: 11 trang PDF, mỗi trang 1 bảng 4 cột + 3 dòng hợp lệ."""
    p = out / "E09-pdf-qua-10-trang.pdf"
    pages: list[list[list[str]]] = []
    for page_no in range(1, 12):
        rows = [
            STD_HEADERS[:4],
            [f"Gạch Viglacera trang {page_no} mẫu A", "Gạch lát nền", "m2", "185.000"],
            [f"Sơn Dulux trang {page_no} mẫu B", "Sơn phủ nội thất", "lít", "115.000"],
            [f"Xi măng Hà Tiên trang {page_no} mẫu C", "Xi măng", "kg", "1.900"],
        ]
        pages.append(rows)
    _write_pdf_tables(p, pages, [66 * mm, 44 * mm, 24 * mm, 36 * mm])
    return p


# ----------------------------------------------------------------------------- Nhóm A: Import qua AI
def a01_bao_gia_dai_ly_gach_son(out: Path) -> Path:
    """C6 [1]: báo giá đại lý gạch + sơn (thùng/lon/hộp, 1 dòng trống giá, dòng ghi chú VAT)."""
    p = out / "A01-bao-gia-dai-ly-gach-son.xlsx"
    rows: list[list[object]] = [
        ["ĐẠI LÝ VẬT LIỆU XÂY DỰNG MINH PHÁT"],
        ["ĐT: 0912 345 678 · ĐC: 128 Nguyễn Trãi, Hà Nội"],
        ["BÁO GIÁ VẬT TƯ HOÀN THIỆN"],
        ["STT", "Tên hàng", "ĐVT", "Đơn giá", "Ghi chú"],
        [1, "Gạch granite Viglacera 60x60 vân đá", "m2", "185.000đ", "Mã VG-6001"],
        [2, "Gạch lát nền Prime 80x80 bóng kính", "m2", "275.000đ", ""],
        [3, "Gạch ốp tường Đồng Tâm 30x60", "hộp", "266.000đ", "1 hộp = 1,44 m2 (8 viên)"],
        [4, "Gạch chống trơn WC Viglacera 30x30", "m2", "145.000đ", ""],
        [5, "Gạch lát sân vườn Prime 50x50", "m2", "", "Liên hệ báo giá theo số lượng"],
        [6, "Sơn phủ nội thất Dulux EasyClean", "thùng 18L", "2.150.000đ", "Màu trắng sứ"],
        [7, "Sơn lót nội thất Jotun Majestic", "lon 5L", "520.000đ", ""],
        [8, "Sơn phủ ngoại thất Kova CT-04", "thùng 18L", "2.480.000đ", "Chống thấm"],
        ["", "Giá trên chưa gồm VAT 8 %", "", "", ""],
    ]
    _write_xlsx(p, [("Báo giá", rows)])
    return p


def a02_nhieu_sheet_theo_nhom(out: Path) -> Path:
    """C6 [1]: 3 sheet Gạch / Sơn / Thạch cao; sheet Sơn trộn sơn lót và sơn phủ."""
    p = out / "A02-nhieu-sheet-theo-nhom.xlsx"
    head = ["Mã", "Sản phẩm", "Quy cách", "Giá bán"]
    gach = [
        head,
        ["VG-60", "Gạch lát nền Viglacera vân đá", "600x600 mm", 185000],
        ["PR-80", "Gạch lát nền Prime bóng kính", "800x800 mm", 270000],
        ["DT-36", "Gạch ốp tường Đồng Tâm trắng", "300x600 mm", 172000],
        ["VG-33", "Gạch lát sân chống trơn", "300x300 mm", 142000],
    ]
    son = [
        head,
        ["DL-LOT", "Sơn lót nội thất Dulux Sealer", "Lon 5L (đơn giá lít)", 92000],
        ["DL-PHU", "Sơn phủ nội thất Dulux EasyClean", "Thùng 18L (đơn giá lít)", 118000],
        ["JT-LOT", "Sơn lót ngoại thất Jotun Tough Shield", "Lon 5L (đơn giá lít)", 125000],
        ["KV-PHU", "Sơn phủ ngoại thất Kova CT-04", "Thùng 18L (đơn giá lít)", 142000],
    ]
    thach_cao = [
        head,
        ["GY-TC", "Tấm thạch cao Gyproc tiêu chuẩn", "1220x2440x9 mm", 68000],
        ["GY-CA", "Tấm thạch cao Gyproc chống ẩm", "1220x2440x9 mm", 89000],
        ["VT-TC", "Tấm thạch cao Vĩnh Tường tiêu chuẩn", "1220x2440x9 mm", 71000],
        ["VT-CL", "Tấm thạch cao Vĩnh Tường chống cháy", "1220x2440x12.7 mm", 118000],
    ]
    _write_xlsx(p, [("Gạch", gach), ("Sơn", son), ("Thạch cao", thach_cao)])
    return p


def a03_ncc_pdf_2_trang(out: Path) -> Path:
    """C6 [1]: PDF 2 trang có lưới, trang 2 tiếp bảng không lặp tiêu đề, 12 dòng gạch + keo bao 25 kg."""
    p = out / "A03-ncc-pdf-2-trang.pdf"
    font = _fonts()
    buf = io.BytesIO()
    doc = SimpleDocTemplate(buf, pagesize=A4, leftMargin=12 * mm, rightMargin=12 * mm, topMargin=14 * mm, bottomMargin=14 * mm)
    from reportlab.lib.styles import ParagraphStyle

    style = ParagraphStyle("tbl2", fontName=font, fontSize=8.5, leading=11)
    rows = [
        ["Mã hàng", "Tên sản phẩm", "Hãng", "Kích thước", "ĐVT", "Đơn giá (VNĐ)"],
        ["VG-01", "Gạch lát nền granite vân đá", "Viglacera", "600x600 mm", "m2", "185.000"],
        ["VG-02", "Gạch lát nền granite bóng kính", "Viglacera", "800x800 mm", "m2", "265.000"],
        ["PR-03", "Gạch ốp tường phòng khách", "Prime", "300x600 mm", "m2", "162.000"],
        ["PR-04", "Gạch ốp tường WC men mờ", "Prime", "300x600 mm", "m2", "158.000"],
        ["DT-05", "Gạch lát nền vân gỗ", "Đồng Tâm", "150x800 mm", "m2", "240.000"],
        ["DT-06", "Gạch lát sân chống trơn", "Đồng Tâm", "400x400 mm", "m2", "148.000"],
        ["VG-07", "Gạch ốp bếp màu kem", "Viglacera", "300x600 mm", "m2", "168.000"],
        ["PR-08", "Gạch lát phòng ngủ xám nhạt", "Prime", "600x600 mm", "m2", "179.000"],
        ["DT-09", "Gạch ốp mặt tiền giả đá", "Đồng Tâm", "300x600 mm", "m2", "195.000"],
        ["WB-10", "Keo dán gạch Weber.tai fix", "Weber", "Bao 25 kg", "bao 25 kg", "310.000"],
        ["WB-11", "Keo dán gạch Weber.tai gres", "Weber", "Bao 25 kg", "bao 25 kg", "420.000"],
        ["CR-12", "Keo dán gạch Crocodile Silver", "Crocodile", "Bao 20 kg", "bao 20 kg", "260.000"],
    ]
    data = [[Paragraph(c, style) for c in r] for r in rows]
    tbl = Table(data, colWidths=[18 * mm, 52 * mm, 24 * mm, 28 * mm, 22 * mm, 32 * mm], repeatRows=0)
    tbl.setStyle(
        TableStyle(
            [
                ("FONT", (0, 0), (-1, -1), font),
                ("GRID", (0, 0), (-1, -1), 0.5, colors.black),
                ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
                ("TOPPADDING", (0, 0), (-1, -1), 28),
                ("BOTTOMPADDING", (0, 0), (-1, -1), 28),
            ]
        )
    )
    doc.build([tbl])
    p.write_bytes(buf.getvalue())
    return p


def a04_thieu_nhom_mo_ho(out: Path) -> Path:
    """C6 [1]: CSV tên ngắn mơ hồ, không có cột nhóm."""
    p = out / "A04-thieu-nhom-mo-ho.csv"
    rows = [
        ["Tên", "Giá", "Ghi chú"],
        ["Keo", 12500, "Bao 25kg"],
        ["Bột trét", 11000, "Bao 40kg"],
        ["Sơn trắng 18L", 1950000, "Thùng 18L"],
        ["Tấm 9mm", 68000, "1220x2440"],
        ["Xi PCB40", 1900, "Bao 50kg"],
        ["Gạch 30x60", 165000, "Men mờ"],
    ]
    _write_csv(p, rows, delimiter=",", bom=True)
    return p


def a05_co_dong_ngoai_danh_muc(out: Path) -> Path:
    """C6 [1]: 4 dòng hợp lệ + 3 dòng ngoài danh mục (Thép D10, Ống PPR 25, Dây điện 2.5)."""
    p = out / "A05-co-dong-ngoai-danh-muc.xlsx"
    rows: list[list[object]] = [
        ["STT", "Tên vật tư", "Nhóm gợi ý", "ĐVT", "Đơn giá"],
        [1, "Gạch lát nền Viglacera 60x60", "Gạch lát nền", "m2", 185000],
        [2, "Thép D10 Hòa Phát", "Thép xây dựng", "kg", 15500],
        [3, "Sơn phủ nội thất Dulux", "Sơn phủ nội thất", "lít", 112000],
        [4, "Ống PPR 25 Tiền Phong", "Ống nước", "m", 42000],
        [5, "Xi măng Hà Tiên PCB40", "Xi măng", "kg", 1900],
        [6, "Dây điện 2.5 Trần Phú", "Thiết bị điện", "m", 9500],
        [7, "Bột bả nội thất Jotun", "Bột bả nội thất", "kg", 11500],
    ]
    _write_xlsx(p, [("Báo giá tổng hợp", rows)])
    return p


def a06_gia_co_vat_va_khoang_trang(out: Path) -> Path:
    """C6 [1]: 2 cột giá (chưa VAT / có VAT), giá có khoảng trắng kiểu PDF, ĐVT M2."""
    p = out / "A06-gia-co-vat-va-khoang-trang.xlsx"
    rows: list[list[object]] = [
        ["Tên sản phẩm", "Nhóm", "ĐVT", "Giá chưa VAT", "Giá có VAT"],
        ["Gạch lát granite Viglacera 60x60", "Gạch lát nền", "M2", "1 85,000", "2 03,500"],
        ["Gạch lát bóng kính Prime 80x80", "Gạch lát nền", "M2", "2 60,000", "2 86,000"],
        ["Gạch ốp tường Đồng Tâm 30x60", "Gạch ốp tường", "M2", "1 68,000", "1 84,800"],
        ["Tấm thạch cao Gyproc 9mm", "Tấm thạch cao", "M2", "68,000", "74,800"],
        ["Gạch lát chống trơn Prime 30x30", "Gạch lát nền", "M2", "1 42,000", "1 56,200"],
    ]
    _write_xlsx(p, [("Báo giá VAT", rows)])
    return p


SAMPLES: list[Callable[[Path], Path]] = [
    t01_dung_mau_day_du,
    t02_chi_cot_bat_buoc,
    t03_tieu_de_khac_ten,
    t04_nhom_ghi_ma_hoac_khong_dau,
    t05_csv_dau_phay,
    t06_csv_cham_phay,
    t07_pdf_co_chu,
    t08_nhap_lai_doi_gia,
    e01_thieu_cot_don_gia,
    e02_loi_tung_dong,
    e03_trung_dong,
    e04_chi_co_tieu_de,
    e05_qua_300_dong,
    e06_excel_cu,
    e07_sai_loai_file,
    e08_pdf_scan_khong_chu,
    e09_pdf_qua_10_trang,
    a01_bao_gia_dai_ly_gach_son,
    a02_nhieu_sheet_theo_nhom,
    a03_ncc_pdf_2_trang,
    a04_thieu_nhom_mo_ho,
    a05_co_dong_ngoai_danh_muc,
    a06_gia_co_vat_va_khoang_trang,
]


def generate_all(out_dir: Path) -> list[Path]:
    """C6 [1]: sinh toàn bộ file mẫu thử vào `out_dir`."""
    out_dir.mkdir(parents=True, exist_ok=True)
    return [fn(out_dir) for fn in SAMPLES]


def main() -> None:
    parser = argparse.ArgumentParser(description="Sinh bộ file mẫu thử Import vật liệu (C6).")
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT, help="Thư mục đầu ra")
    args = parser.parse_args()
    written = generate_all(args.out)
    for p in written:
        print(f"wrote {p} ({p.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
