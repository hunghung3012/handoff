"""C6 [3]: kiểm thử bộ file mẫu thử đã commit trong data/samples/material-import/."""

from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path

import pytest

from estimator.material_import import CategoryRef, ImportFileError, extract_tables, parse_template

REPO_ROOT = Path(__file__).resolve().parents[3]
SAMPLES_DIR = REPO_ROOT / "data" / "samples" / "material-import"
SCRIPT_PATH = Path(__file__).resolve().parents[1] / "scripts" / "make_import_samples.py"
_CATALOG_CFG = json.loads((REPO_ROOT / "data" / "catalog" / "catalog.json").read_text(encoding="utf-8"))
CATS = [CategoryRef(id=c["id"], name=c["name"], unit=c["unit"]) for c in _CATALOG_CFG["material_categories"]
        if not c.get("keep_unit")]

TEMPLATE_OK_CASES: list[tuple[str, int]] = [
    ("T01-dung-mau-day-du.xlsx", 10),
    ("T02-chi-cot-bat-buoc.xlsx", 5),
    ("T03-tieu-de-khac-ten.xlsx", 6),
    ("T04-nhom-ghi-ma-hoac-khong-dau.xlsx", 5),
    ("T05-csv-dau-phay.csv", 5),
    ("T06-csv-cham-phay.csv", 5),
    ("T07-pdf-co-chu.pdf", 5),
    ("T08-nhap-lai-doi-gia.xlsx", 10),
]

TEMPLATE_ERR_CASES: list[tuple[str, str]] = [
    ("E01-thieu-cot-don-gia.xlsx", "Không thấy dòng tiêu đề đúng mẫu"),
    ("E03-trung-dong.xlsx", "Trùng dòng 2"),
    ("E04-chi-co-tieu-de.xlsx", "Bảng không có dòng dữ liệu nào"),
    ("E05-qua-300-dong.xlsx", "File quá giới hạn (300 dòng"),
    ("E09-pdf-qua-10-trang.pdf", "File quá giới hạn"),
]

FILE_ERROR_CASES: list[tuple[str, str]] = [
    ("E06-excel-cu.xls", r"\.xls \(Excel 97-2003\) chưa hỗ trợ"),
    ("E07-sai-loai-file.docx", r"Chỉ nhận Excel \(\.xlsx\), CSV hoặc PDF"),
    ("E08-pdf-scan-khong-chu.pdf", r"PDF không có chữ"),
]

E02_EXPECTED_ERRORS: list[tuple[int, str, str]] = [
    (2, "Tên vật liệu", "Bắt buộc, đang trống"),
    (3, "Nhóm", "không có. Chọn 1 trong"),
    (4, "Đơn vị", "tính theo lít, file ghi 'thùng'"),
    (5, "Đơn giá (đồng)", "không phải số tiền nguyên đồng"),
    (6, "Đơn giá (đồng)", "không phải số tiền nguyên đồng"),
    (7, "Đơn giá (đồng)", "không phải số tiền nguyên đồng"),
    (8, "Ngày báo giá", "không phải ngày"),
    (9, "Tên vật liệu", "Dài quá 200 ký tự"),
    (10, "Nhóm", "Bắt buộc, đang trống"),
]

AI_EXTRACT_CASES: list[str] = [
    "A01-bao-gia-dai-ly-gach-son.xlsx",
    "A02-nhieu-sheet-theo-nhom.xlsx",
    "A03-ncc-pdf-2-trang.pdf",
    "A04-thieu-nhom-mo-ho.csv",
    "A05-co-dong-ngoai-danh-muc.xlsx",
    "A06-gia-co-vat-va-khoang-trang.xlsx",
]


@pytest.mark.parametrize(("filename", "expected_count"), TEMPLATE_OK_CASES)
def test_template_ok_samples(filename: str, expected_count: int) -> None:
    """C6 [3]: nhóm T đọc qua parse_template thành công, đủ số dòng."""
    res = parse_template(filename, (SAMPLES_DIR / filename).read_bytes(), CATS)
    assert res.errors == []
    assert len(res.rows) == expected_count


def test_t01_formats_and_t08_keys() -> None:
    """C6 [3]: T01 chuẩn hoá giá 1,350,000, ngày Excel ISO, đủ 10 nhóm; T08 khớp khoá với T01."""
    assert len(CATS) == 10
    t01 = parse_template("T01-dung-mau-day-du.xlsx", (SAMPLES_DIR / "T01-dung-mau-day-du.xlsx").read_bytes(), CATS)
    t08 = parse_template("T08-nhap-lai-doi-gia.xlsx", (SAMPLES_DIR / "T08-nhap-lai-doi-gia.xlsx").read_bytes(), CATS)
    assert t01.rows[2].unit_price_vnd == 1350000
    assert t01.rows[2].quoted_at == "2026-12-01"
    assert len({r.category_id for r in t01.rows}) == 10
    assert [(r.name, r.category_id, r.brand, r.spec) for r in t01.rows] == [
        (r.name, r.category_id, r.brand, r.spec) for r in t08.rows
    ]


@pytest.mark.parametrize(("filename", "expected_msg"), TEMPLATE_ERR_CASES)
def test_template_error_samples(filename: str, expected_msg: str) -> None:
    """C6 [3]: nhóm E01, E03, E04, E05, E09 trả rows rỗng và đúng thông điệp lỗi."""
    res = parse_template(filename, (SAMPLES_DIR / filename).read_bytes(), CATS)
    assert res.rows == []
    assert any(expected_msg in e.message for e in res.errors)


def test_e02_row_by_row_errors() -> None:
    """C6 [3]: E02 có đúng 9 lỗi ở các dòng 2–10 và đúng cột, không nhập dòng 11."""
    res = parse_template("E02-loi-tung-dong.xlsx", (SAMPLES_DIR / "E02-loi-tung-dong.xlsx").read_bytes(), CATS)
    assert res.rows == []
    assert len(res.errors) == len(E02_EXPECTED_ERRORS)
    for err, (exp_row, exp_col, exp_sub) in zip(res.errors, E02_EXPECTED_ERRORS, strict=True):
        assert err.row == exp_row
        assert err.column == exp_col
        assert exp_sub in err.message


@pytest.mark.parametrize(("filename", "pattern"), FILE_ERROR_CASES)
def test_invalid_file_samples(filename: str, pattern: str) -> None:
    """C6 [3]: nhóm E06–E08 ném ImportFileError đúng thông điệp."""
    with pytest.raises(ImportFileError, match=pattern):
        parse_template(filename, (SAMPLES_DIR / filename).read_bytes(), CATS)


@pytest.mark.parametrize("filename", AI_EXTRACT_CASES)
def test_ai_samples_extractable(filename: str) -> None:
    """C6 [3]: nhóm A đọc được qua extract_tables, kèm kiểm riêng cho A02 và A03."""
    tables = extract_tables(filename, (SAMPLES_DIR / filename).read_bytes())
    assert tables.sheets
    if filename == "A02-nhieu-sheet-theo-nhom.xlsx":
        assert [s.name for s in tables.sheets] == ["Gạch", "Sơn", "Thạch cao"]
    if filename == "A03-ncc-pdf-2-trang.pdf":
        assert len(tables.sheets) >= 2
        total_rows = sum(len(s.rows) for s in tables.sheets)
        assert total_rows >= 13  # 1 dòng tiêu đề + 12 dòng dữ liệu


def test_generator_script_matches_committed_filenames(tmp_path: Path) -> None:
    """C6 [3]: chạy lại make_import_samples.py ra đúng tập tên file đã commit."""
    proc = subprocess.run(
        [sys.executable, str(SCRIPT_PATH), "--out", str(tmp_path)],
        capture_output=True,
        text=True,
        check=True,
    )
    assert "wrote" in proc.stdout
    generated = {p.name for p in tmp_path.iterdir() if p.is_file()}
    committed = {p.name for p in SAMPLES_DIR.iterdir() if p.is_file() and p.name != "README.md"}
    assert generated == committed
    assert len(generated) == 23
