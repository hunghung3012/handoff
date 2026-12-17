"""C1 (số 13): thợ nhập vật liệu từ Excel / CSV / PDF có chữ. Chưa OCR (PDF scan).

Hai cách dùng, cùng bộ đọc bảng:
- "Theo mẫu" (`parse_template`): file đúng mẫu (tiêu đề cột cố định, tải ở `template_xlsx`). Sai định dạng → danh sách lỗi
  theo dòng / cột, không nhập dòng nào. Giá về số nguyên đồng bằng `parse_price` (luật 1: tiền chuẩn hoá ở estimator).
- "Qua AI" (`extract_tables`): đọc nguyên bảng thô (không cần đúng mẫu) cho trợ lý AI ghép cột.
"""

from __future__ import annotations

import csv
import io
import re
from dataclasses import dataclass, field
from datetime import date, datetime
from decimal import Decimal

from pydantic import BaseModel, Field

from .catalog_import.parse import parse_price
from .materials import fold

MAX_BYTES = 10 * 1024 * 1024
MAX_ROWS = 300
MAX_PDF_PAGES = 10
MAX_CELL = 300


class ImportFileError(ValueError):
    """File không đọc được / sai loại / quá giới hạn. API trả 422 với thông điệp tiếng Việt."""


@dataclass(frozen=True)
class Column:
    key: str
    label: str
    required: bool
    max_len: int
    aliases: tuple[str, ...]


# Thứ tự = thứ tự cột trong file mẫu. aliases: tiêu đề đã bỏ dấu, chữ thường, bỏ '*' và phần trong ngoặc.
COLUMNS: tuple[Column, ...] = (
    Column("name", "Tên vật liệu", True, 200, ("ten vat lieu", "ten", "ten hang", "ten san pham")),
    Column("category", "Nhóm", True, 120, ("nhom", "nhom vat lieu", "loai")),
    Column("unit", "Đơn vị", False, 20, ("don vi", "dvt", "don vi tinh")),
    Column("unit_price", "Đơn giá (đồng)", True, 30, ("don gia", "gia", "don gia ban")),
    Column("code", "Mã SP", False, 60, ("ma sp", "ma", "ma san pham", "ma hang")),
    Column("brand", "Hãng", False, 120, ("hang", "thuong hieu", "hang sx", "nha san xuat")),
    Column("spec", "Quy cách", False, 200, ("quy cach", "kich thuoc", "quy cach kich thuoc")),
    Column("color", "Màu", False, 60, ("mau", "mau sac")),
    Column("origin", "Xuất xứ", False, 60, ("xuat xu",)),
    Column("supplier", "Nhà cung cấp", False, 120, ("nha cung cap", "ncc", "dai ly")),
    Column("quoted_at", "Ngày báo giá", False, 20, ("ngay bao gia", "ngay")),
    Column("note", "Ghi chú", False, 300, ("ghi chu",)),
)
BY_KEY = {c.key: c for c in COLUMNS}

# Đơn vị viết kiểu khác nhau (đã bỏ dấu, bỏ khoảng trắng) → đơn vị chuẩn của nhóm (m2, lít, kg).
UNIT_ALIASES = {"m2": "m2", "metvuong": "m2", "lit": "lít", "l": "lít", "kg": "kg", "kilogam": "kg"}


def norm_unit(s: str) -> str:
    f = fold(s).replace(" ", "").replace("²", "2")
    return UNIT_ALIASES.get(f, f)


class Sheet(BaseModel):
    name: str
    rows: list[list[str]]


class Tables(BaseModel):
    kind: str = Field(description="xlsx | csv | pdf")
    sheets: list[Sheet]
    truncated: bool = False


class CategoryRef(BaseModel):
    id: str
    name: str
    unit: str


class ParsedRow(BaseModel):
    row: int = Field(description="số dòng trong file (1 = dòng đầu)")
    name: str
    category_id: str
    unit: str
    unit_price_vnd: int
    code: str | None = None
    brand: str | None = None
    spec: str | None = None
    color: str | None = None
    origin: str | None = None
    supplier: str | None = None
    quoted_at: str | None = None
    note: str | None = None


class RowError(BaseModel):
    sheet: str | None = None
    row: int | None = None
    column: str | None = None
    message: str


class ParseResult(BaseModel):
    kind: str
    sheet: str | None = None
    rows: list[ParsedRow] = Field(default_factory=list)
    errors: list[RowError] = Field(default_factory=list)


# ----------------------------------------------------------------------------- đọc bảng
def _cell(v: object) -> str:
    if v is None:
        return ""
    if isinstance(v, datetime):
        return v.date().isoformat()
    if isinstance(v, date):
        return v.isoformat()
    if isinstance(v, float) and v.is_integer():
        v = int(v)
    return re.sub(r"\s+", " ", str(v)).strip()[:MAX_CELL]


def _kind(filename: str, data: bytes) -> str:
    name = filename.lower()
    if data[:4] == b"%PDF":
        return "pdf"
    if data[:2] == b"PK" and name.endswith((".xlsx", ".xlsm")):
        return "xlsx"
    if name.endswith(".csv"):
        return "csv"
    if name.endswith(".xls"):
        raise ImportFileError("File .xls (Excel 97-2003) chưa hỗ trợ: mở bằng Excel rồi lưu lại dạng .xlsx")
    raise ImportFileError("Chỉ nhận Excel (.xlsx), CSV hoặc PDF")


def extract_tables(filename: str, data: bytes) -> Tables:
    """Đọc mọi bảng trong file thành ô chữ (không suy diễn). Tối đa MAX_ROWS dòng có dữ liệu, MAX_PDF_PAGES trang."""
    if len(data) > MAX_BYTES:
        raise ImportFileError("File quá 10 MB")
    kind = _kind(filename, data)
    sheets: list[Sheet] = []
    budget = MAX_ROWS
    truncated = False

    def take(rows: list[list[str]]) -> list[list[str]]:
        nonlocal budget, truncated
        rows = [r for r in rows if any(r)]
        if len(rows) > budget:
            truncated = True
            rows = rows[:budget]
        budget -= len(rows)
        return rows

    if kind == "xlsx":
        from openpyxl import load_workbook

        try:
            wb = load_workbook(io.BytesIO(data), read_only=True, data_only=True)
        except Exception as e:
            raise ImportFileError(f"Không mở được file Excel: {e}") from e
        for ws in wb.worksheets:
            rows = take([[_cell(v) for v in r] for r in ws.iter_rows(values_only=True)])
            if rows:
                width = max(len(r) for r in rows)
                sheets.append(Sheet(name=ws.title, rows=[r + [""] * (width - len(r)) for r in rows]))
            if budget <= 0:
                break
    elif kind == "csv":
        text = data.decode("utf-8-sig", errors="replace")
        try:
            dialect = csv.Sniffer().sniff(text[:4096], delimiters=",;\t")
        except csv.Error:
            dialect = csv.excel
        sheets.append(Sheet(name="CSV", rows=take([[_cell(c) for c in r] for r in csv.reader(io.StringIO(text), dialect)])))
    else:
        import pdfplumber

        try:
            pdf = pdfplumber.open(io.BytesIO(data))
        except Exception as e:
            raise ImportFileError(f"Không mở được PDF: {e}") from e
        with pdf:
            if len(pdf.pages) > MAX_PDF_PAGES:
                truncated = True
            any_text = False
            for no, page in enumerate(pdf.pages[:MAX_PDF_PAGES], start=1):
                if (page.extract_text() or "").strip():
                    any_text = True
                for i, table in enumerate(page.extract_tables(), start=1):
                    rows = take([[_cell(c) for c in r] for r in table])
                    if rows:
                        sheets.append(Sheet(name=f"Trang {no} · bảng {i}", rows=rows))
                if budget <= 0:
                    break
            if not any_text:
                raise ImportFileError("PDF không có chữ (ảnh scan): chưa hỗ trợ OCR, hãy dùng Excel hoặc PDF xuất từ Excel")
    if not sheets:
        raise ImportFileError("Không tìm thấy bảng dữ liệu nào trong file")
    return Tables(kind=kind, sheets=sheets, truncated=truncated)


# ----------------------------------------------------------------------------- theo mẫu
def _header_key(cell: str) -> str | None:
    h = fold(re.sub(r"\(.*?\)|\*", " ", cell))
    h = re.sub(r"[^a-z0-9 ]", " ", h)
    h = re.sub(r"\s+", " ", h).strip()
    for c in COLUMNS:
        if h in c.aliases:
            return c.key
    return None


def _find_header(sheet: Sheet) -> tuple[int, dict[int, str]] | None:
    """Dòng tiêu đề trong 10 dòng đầu: có đủ các cột bắt buộc."""
    required = {c.key for c in COLUMNS if c.required}
    for i, row in enumerate(sheet.rows[:10]):
        cols = {j: k for j, cell in enumerate(row) if (k := _header_key(cell))}
        if required <= set(cols.values()):
            return i, cols
    return None


def _date(s: str) -> str | None:
    for fmt in ("%Y-%m-%d", "%d/%m/%Y", "%d-%m-%Y", "%d.%m.%Y"):
        try:
            return datetime.strptime(s, fmt).date().isoformat()
        except ValueError:
            continue
    return None


def _price(s: str) -> int | None:
    p = parse_price(s)
    if p is None:
        # Ô số Excel đọc ra "185000" hoặc "185000.0"
        try:
            d = Decimal(s.replace(" ", ""))
        except ArithmeticError:  # InvalidOperation là ArithmeticError
            return None
        if d != d.to_integral_value():
            return None
        p = d
    return int(p) if p > 0 else None


@dataclass
class _RowCtx:
    sheet: str
    row: int
    errors: list[RowError] = field(default_factory=list)

    def err(self, column: str | None, message: str) -> None:
        self.errors.append(RowError(sheet=self.sheet, row=self.row, column=column, message=message))


def parse_template(filename: str, data: bytes, categories: list[CategoryRef]) -> ParseResult:
    """File theo mẫu → dòng đã chuẩn hoá. Có bất kỳ lỗi nào thì `rows` rỗng (không nhập nửa vời)."""
    tables = extract_tables(filename, data)
    if tables.truncated:
        return ParseResult(kind=tables.kind, errors=[RowError(
            message=f"File quá giới hạn ({MAX_ROWS} dòng / {MAX_PDF_PAGES} trang): tách thành nhiều file")])
    found = next(((s, h) for s in tables.sheets if (h := _find_header(s))), None)
    if not found:
        need = ", ".join(c.label for c in COLUMNS if c.required)
        return ParseResult(kind=tables.kind, errors=[RowError(
            message=f"Không thấy dòng tiêu đề đúng mẫu (cần các cột: {need}). Tải file mẫu và điền theo đúng tiêu đề cột")])
    sheet, (head_idx, cols) = found
    by_id = {c.id: c for c in categories}
    by_name = {fold(c.name): c for c in categories}
    rows: list[ParsedRow] = []
    errors: list[RowError] = []
    seen: dict[tuple, int] = {}
    for offset, raw in enumerate(sheet.rows[head_idx + 1:], start=head_idx + 2):
        vals = {k: (raw[j] if j < len(raw) else "") for j, k in cols.items()}
        if not any(vals.values()):
            continue
        ctx = _RowCtx(sheet.name, offset)
        for k, v in vals.items():
            col = BY_KEY[k]
            if col.required and not v:
                ctx.err(col.label, "Bắt buộc, đang trống")
            elif len(v) > col.max_len:
                ctx.err(col.label, f"Dài quá {col.max_len} ký tự")
        cat = by_id.get(vals.get("category", "")) or by_name.get(fold(vals.get("category", "")))
        if vals.get("category") and not cat:
            ctx.err(BY_KEY["category"].label, f"Nhóm '{vals['category']}' không có. Chọn 1 trong: "
                    + ", ".join(c.name for c in categories))
        unit = None
        if cat:
            unit = cat.unit
            given = vals.get("unit", "")
            if given and norm_unit(given) != norm_unit(cat.unit):
                ctx.err(BY_KEY["unit"].label, f"Nhóm {cat.name} tính theo {cat.unit}, file ghi '{given}'. "
                        f"Quy đổi giá về đồng/{cat.unit} hoặc để trống cột này")
        price = None
        if vals.get("unit_price"):
            price = _price(vals["unit_price"])
            if price is None:
                ctx.err(BY_KEY["unit_price"].label, f"'{vals['unit_price']}' không phải số tiền nguyên đồng > 0")
        quoted = None
        if vals.get("quoted_at"):
            quoted = _date(vals["quoted_at"])
            if quoted is None:
                ctx.err(BY_KEY["quoted_at"].label, f"'{vals['quoted_at']}' không phải ngày (dd/mm/yyyy)")
        if not ctx.errors and cat and price is not None:
            key = (fold(vals["name"]), cat.id, fold(vals.get("brand")), fold(vals.get("spec")))
            if key in seen:
                ctx.err(None, f"Trùng dòng {seen[key]} (cùng tên, nhóm, hãng, quy cách)")
            else:
                seen[key] = offset
                opt = {k: (vals.get(k) or None) for k in ("code", "brand", "spec", "color", "origin", "supplier", "note")}
                rows.append(ParsedRow(row=offset, name=vals["name"], category_id=cat.id, unit=unit or cat.unit,
                                      unit_price_vnd=price, quoted_at=quoted, **opt))
        errors += ctx.errors
    if not rows and not errors:
        errors.append(RowError(sheet=sheet.name, message="Bảng không có dòng dữ liệu nào dưới tiêu đề"))
    return ParseResult(kind=tables.kind, sheet=sheet.name, rows=[] if errors else rows, errors=errors[:200])


def template_xlsx(categories: list[CategoryRef]) -> bytes:
    """File Excel mẫu: sheet 'Vật liệu' (tiêu đề + 2 dòng ví dụ, cột Nhóm chọn từ danh sách) + sheet 'Nhóm vật liệu'."""
    from openpyxl import Workbook
    from openpyxl.styles import Alignment, Font, PatternFill
    from openpyxl.worksheet.datavalidation import DataValidation

    wb = Workbook()
    ws = wb.active
    ws.title = "Vật liệu"
    ws.append([c.label + ("*" if c.required else "") for c in COLUMNS])
    for cell in ws[1]:
        cell.font = Font(bold=True, color="FFFFFF")
        cell.fill = PatternFill("solid", fgColor="0F766E")
        cell.alignment = Alignment(vertical="center")
    ex = {c.id: c for c in categories}
    tile = ex.get("gach-lat-nen") or (categories[0] if categories else None)
    paint = ex.get("son-noi-that") or tile
    if tile:
        ws.append(["Gạch granite 60x60 vân gỗ", tile.name, tile.unit, 185000, "VG6601", "Viglacera", "600x600 mm",
                   "Nâu", "Việt Nam", "Đại lý Minh Phát", "15/12/2026", "Giá chưa VAT"])
    if paint:
        ws.append(["Sơn nội thất cao cấp", paint.name, paint.unit, 98000, "", "Dulux", "Thùng 5 lít",
                   "Trắng", "Việt Nam", "", "", "Quy đổi giá về đồng/lít"])
    widths = [32, 20, 9, 16, 12, 14, 16, 10, 12, 20, 14, 26]
    for i, w in enumerate(widths):
        ws.column_dimensions[chr(ord("A") + i)].width = w
    ws.freeze_panes = "A2"

    ref = wb.create_sheet("Nhóm vật liệu")
    ref.append(["Nhóm", "Đơn vị", "Mã nhóm"])
    for cell in ref[1]:
        cell.font = Font(bold=True)
    for c in categories:
        ref.append([c.name, c.unit, c.id])
    ref.column_dimensions["A"].width = 24
    ref.column_dimensions["C"].width = 22
    if categories:
        dv = DataValidation(type="list", formula1=f"='Nhóm vật liệu'!$A$2:$A${len(categories) + 1}", allow_blank=False,
                            showErrorMessage=True, error="Chọn nhóm có trong sheet 'Nhóm vật liệu'")
        ws.add_data_validation(dv)
        dv.add(f"B2:B{MAX_ROWS + 1}")
    buf = io.BytesIO()
    wb.save(buf)
    return buf.getvalue()
