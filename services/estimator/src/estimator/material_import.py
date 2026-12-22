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
    """C6 [2]: row_numbers giữ vị trí trong bảng gốc trước khi lọc dòng trống."""

    name: str
    rows: list[list[str]]
    row_numbers: list[int] | None = None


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

    def take(name: str, rows: list[list[str]]) -> Sheet:
        """C6 [2]: giữ số dòng gốc song song với các dòng dùng để ghép cột."""
        nonlocal budget, truncated
        indexed = [(n, r) for n, r in enumerate(rows, 1) if any(r)]
        if len(indexed) > budget:
            truncated = True
            indexed = indexed[:budget]
        budget -= len(indexed)
        return Sheet(name=name, rows=[r for _, r in indexed], row_numbers=[n for n, _ in indexed])

    if kind == "xlsx":
        from openpyxl import load_workbook

        try:
            wb = load_workbook(io.BytesIO(data), read_only=True, data_only=True)
        except Exception as e:
            raise ImportFileError(f"Không mở được file Excel: {e}") from e
        for ws in wb.worksheets:
            sheet = take(ws.title, [[_cell(v) for v in r] for r in ws.iter_rows(values_only=True)])
            if sheet.rows:
                width = max(len(r) for r in sheet.rows)
                for row in sheet.rows:
                    row.extend([""] * (width - len(row)))
                sheets.append(sheet)
            if budget <= 0:
                break
    elif kind == "csv":
        text = data.decode("utf-8-sig", errors="replace")
        try:
            dialect = csv.Sniffer().sniff(text[:4096], delimiters=",;\t")
        except csv.Error:
            dialect = csv.excel
        sheets.append(take("CSV", [[_cell(c) for c in r] for r in csv.reader(io.StringIO(text), dialect)]))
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
                    sheet = take(f"Trang {no} · bảng {i}", [[_cell(c) for c in r] for r in table])
                    if sheet.rows:
                        sheets.append(sheet)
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


# Báo giá hay ghi kèm đơn vị tiền: "185.000đ", "185.000 VNĐ", "₫185,000", "185.000 đồng".
_CURRENCY = re.compile(r"(?i)\s*(vn[dđ]|đồng|dong|đ|₫)\s*\.?")


def _price(s: str) -> int | None:
    s = _CURRENCY.sub("", s).strip()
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


# ----------------------------------------------------------------------------- qua AI: áp cách ghép cột + sửa của AI
# AI (service assistant) KHÔNG trả bảng vật liệu: nó trả cách ghép cột + vài ô sửa theo lời người dùng. Estimator dựng
# bảng từ chính file đã đọc và kiểm nguồn từng con số tiền (luật 4: AI không tự ra số tiền):
# - giá lấy từ ô trong file → nguồn "document";
# - giá người dùng nói trong chat → phải thấy đúng số đó trong tin nhắn của người dùng → nguồn "user";
# - giá tham khảo Sở XD → phải là sản phẩm có trong catalog, cùng nhóm, đúng giá công bố → nguồn "catalog".
FIELDS = tuple(c.key for c in COLUMNS)
PATCH_FIELDS = (*[f for f in FIELDS if f not in ("unit_price", "category")], "unit_price_vnd", "category_id")


class Mapping(BaseModel):
    """Cách đọc 1 bảng: cột nào là trường nào, dữ liệu từ dòng nào (số dòng như AI thấy: R1 = dòng đầu của bảng)."""

    sheet: str
    first_row: int = Field(ge=1)
    last_row: int | None = None
    columns: dict[str, int] = Field(default_factory=dict, description="trường → chỉ số cột (0 = cột đầu)")
    category_id: str | None = Field(default=None, description="nhóm chung cho mọi dòng của bảng")
    category_by_value: dict[str, str] = Field(default_factory=dict, description="giá trị ô cột nhóm → mã nhóm")


class Patch(BaseModel):
    ref: str = Field(description="'<tên bảng>!R<số dòng>'")
    field: str
    value: str | int | None = None
    price_source: str | None = Field(default=None, description="unit_price_vnd: user | catalog")
    catalog_material_id: str | None = None


class CatalogPrice(BaseModel):
    id: str
    category_id: str
    name: str
    unit_price: int | None


class ApplyRequest(BaseModel):
    document: Tables
    mappings: list[Mapping] = Field(default_factory=list)
    patches: list[Patch] = Field(default_factory=list)
    excluded: list[str] = Field(default_factory=list)
    user_texts: list[str] = Field(default_factory=list, description="mọi tin nhắn người dùng (để kiểm giá 'user')")


class DraftRow(BaseModel):
    ref: str
    name: str | None = None
    category_id: str | None = None
    unit: str | None = None
    unit_price_vnd: int | None = None
    price_source: str | None = None
    price_ref: str | None = None
    code: str | None = None
    brand: str | None = None
    spec: str | None = None
    color: str | None = None
    origin: str | None = None
    supplier: str | None = None
    quoted_at: str | None = None
    note: str | None = None
    #: trường do AI điền / sửa (không lấy nguyên văn từ file)
    ai_filled: list[str] = Field(default_factory=list)
    #: lỗi chặn nhập (thiếu tên / nhóm / giá, sai đơn vị…)
    issues: list[str] = Field(default_factory=list)
    #: lưu ý không chặn (AI bỏ giá không có nguồn…)
    notes: list[str] = Field(default_factory=list)
    ok: bool = False


class ApplyResponse(BaseModel):
    rows: list[DraftRow]
    total: int
    ok: int


_AMOUNT = re.compile(r"(\d+(?:[.,]\d+)*)(?:\s*(k|nghìn|ngàn|nghin|ngan|tr|triệu|trieu)(?!\w))?", re.IGNORECASE)


def amounts_in(text: str) -> set[int]:
    """Số tiền người dùng gõ: '185000', '185.000', '185k', '1,2 triệu' → số nguyên đồng."""
    out: set[int] = set()
    for num, unit in _AMOUNT.findall(text):
        mult = {"k": 1000, "nghìn": 1000, "ngàn": 1000, "nghin": 1000, "ngan": 1000,
                "tr": 1_000_000, "triệu": 1_000_000, "trieu": 1_000_000}.get(unit.lower(), 1)
        if re.fullmatch(r"\d{1,3}([.,]\d{3})+", num):
            out.add(int(re.sub(r"[.,]", "", num)) * mult)
        try:
            v = Decimal(num.replace(",", ".")) * mult
        except ArithmeticError:
            continue
        if v == v.to_integral_value():
            out.add(int(v))
    return out


def apply_mapping(req: ApplyRequest, categories: list[CategoryRef], catalog: dict[str, CatalogPrice]) -> ApplyResponse:
    cats = {c.id: c for c in categories}
    by_name = {fold(c.name): c for c in categories}
    sheets = {s.name: s for s in req.document.sheets}
    said = set().union(*(amounts_in(t) for t in req.user_texts)) if req.user_texts else set()
    patches: dict[str, list[Patch]] = {}
    for p in req.patches:
        patches.setdefault(p.ref, []).append(p)
    excluded = set(req.excluded)
    rows: list[DraftRow] = []
    for m in req.mappings:
        sheet = sheets.get(m.sheet)
        if sheet is None:
            continue
        width = max((len(r) for r in sheet.rows), default=0)
        cols = {k: v for k, v in m.columns.items() if k in FIELDS and 0 <= v < width}
        last = min(m.last_row or len(sheet.rows), len(sheet.rows))
        for n in range(m.first_row, last + 1):
            ref = f"{sheet.name}!R{n}"
            raw = sheet.rows[n - 1]
            vals = {k: (raw[j] if j < len(raw) else "").strip() for k, j in cols.items()}
            if ref in excluded or not any(vals.values()):
                continue
            rows.append(_build_row(ref, vals, m, patches.get(ref, []), cats, by_name, catalog, said))
    return ApplyResponse(rows=rows, total=len(rows), ok=sum(r.ok for r in rows))


def _build_row(ref: str, vals: dict[str, str], m: Mapping, patches: list[Patch], cats: dict[str, CategoryRef],
               by_name: dict[str, CategoryRef], catalog: dict[str, CatalogPrice], said: set[int]) -> DraftRow:
    r = DraftRow(ref=ref)
    for k in ("name", "code", "brand", "spec", "color", "origin", "supplier", "note"):
        if vals.get(k):
            setattr(r, k, vals[k][:BY_KEY[k].max_len])
    if vals.get("quoted_at"):
        r.quoted_at = _date(vals["quoted_at"])
        if r.quoted_at is None:
            r.notes.append(f"Ngày báo giá '{vals['quoted_at']}' không đọc được, đã bỏ")
    # Nhóm: ô cột nhóm (theo bảng tra AI đưa, hoặc trùng tên/mã nhóm) → nhóm chung của bảng.
    cell_cat = vals.get("category", "")
    cat = None
    if cell_cat:
        cid = m.category_by_value.get(cell_cat)
        cat = cats.get(cid or "") or cats.get(cell_cat) or by_name.get(fold(cell_cat))
    if cat is None and m.category_id:
        cat = cats.get(m.category_id)
        if cat:
            r.ai_filled.append("category_id")
    file_unit = vals.get("unit", "")
    unit_ok = False
    if vals.get("unit_price"):
        r.unit_price_vnd = _price(vals["unit_price"])
        if r.unit_price_vnd is None:
            r.issues.append(f"Giá '{vals['unit_price']}' không đọc được thành số tiền")
        else:
            r.price_source = "document"
    for p in patches:
        if p.field == "category_id":
            c = cats.get(str(p.value or ""))
            if c:
                cat = c
                _mark(r, "category_id")
        elif p.field == "unit":
            # AI chỉ được xác nhận "giá đã là theo đơn vị của nhóm" (người dùng đã trả lời), không đổi đơn vị.
            unit_ok = True
        elif p.field == "unit_price_vnd":
            _price_patch(r, p, catalog, said, cat)
        elif p.field in PATCH_FIELDS:
            v = None if p.value in (None, "") else str(p.value)
            if p.field == "quoted_at" and v:
                v = _date(v)
            setattr(r, p.field, v[:BY_KEY[p.field].max_len] if v and p.field in BY_KEY else v)
            _mark(r, p.field)
    if cat is None and r.name:
        # Tên đã chứa nguyên tên nhóm ("Gạch lát nền Prime…", "Sơn phủ nội thất Dulux…") mà AI chưa gán: lấy theo tên,
        # tô vàng để người dùng soát (model nhẹ hay bỏ sót, thấy khi chạy thật file mẫu A01).
        name = fold(r.name)
        hits = [c for k, c in by_name.items() if k and k in name]
        if hits:
            cat = max(hits, key=lambda c: len(fold(c.name)))
            _mark(r, "category_id")
            r.notes.append(f"Nhóm '{cat.name}' lấy theo tên vật liệu")
    if cat:
        r.category_id, r.unit = cat.id, cat.unit
        if file_unit and norm_unit(file_unit) != norm_unit(cat.unit) and not unit_ok:
            if r.price_source == "user":
                # Giá người dùng tự nói trong chat là giá theo đơn vị của nhóm (AI đã hỏi theo đơn vị đó).
                r.notes.append(f"File ghi '{file_unit}', giá anh/chị báo được hiểu là đồng/{cat.unit}")
            else:
                r.issues.append(f"File ghi đơn vị '{file_unit}', nhóm {cat.name} tính theo {cat.unit}: cần quy đổi giá")
        if r.price_ref and catalog.get(r.price_ref) and catalog[r.price_ref].category_id != cat.id:
            r.notes.append("Giá tham khảo Sở XD khác nhóm, đã bỏ")
            r.unit_price_vnd = r.price_source = r.price_ref = None
    else:
        r.issues.append("Chưa xác định được nhóm vật liệu")
    if not r.name:
        r.issues.append("Thiếu tên vật liệu")
    if r.unit_price_vnd is None and not any(i.startswith("Giá '") for i in r.issues):
        r.issues.append("Thiếu đơn giá")
    r.ok = not r.issues
    return r


def _mark(r: DraftRow, f: str) -> None:
    if f not in r.ai_filled:
        r.ai_filled.append(f)


def _price_patch(r: DraftRow, p: Patch, catalog: dict[str, CatalogPrice], said: set[int], cat: CategoryRef | None) -> None:
    try:
        v = int(p.value) if p.value is not None else None
    except (TypeError, ValueError):
        v = None
    if p.price_source == "user" and v and v > 0:
        if v in said:
            r.unit_price_vnd, r.price_source, r.price_ref = v, "user", None
            r.issues = [i for i in r.issues if not i.startswith("Giá '")]
            _mark(r, "unit_price_vnd")
        else:
            r.notes.append(f"AI điền giá {v:,} đ nhưng không thấy số này trong tin nhắn của anh/chị, đã bỏ".replace(",", "."))
    elif p.price_source == "catalog" and p.catalog_material_id:
        mat = catalog.get(p.catalog_material_id)
        if mat is None or mat.unit_price is None:
            r.notes.append("AI chọn giá tham khảo không có trong catalog Sở XD, đã bỏ")
        else:
            # Lấy đúng giá công bố, không lấy số AI ghi.
            r.unit_price_vnd, r.price_source, r.price_ref = mat.unit_price, "catalog", mat.id
            r.issues = [i for i in r.issues if not i.startswith("Giá '")]
            _mark(r, "unit_price_vnd")
    else:
        r.notes.append("AI điền giá không rõ nguồn, đã bỏ")
