"""C1: danh mục vật liệu chọn được, dựng từ dòng giá nguyên văn của công bố giá (catalog.published_prices).

- Phân nhóm theo quy tắc trong data/catalog/catalog.json → "material_categories" (regex trên nhóm + tên sản phẩm).
- Quy đổi giá về đúng đơn vị của tài nguyên định mức (m2, lít, kg) và GHI LẠI cách quy đổi:
  đ/viên ÷ diện tích viên, đ/tấm ÷ diện tích tấm, đ/bao|lon|thùng ÷ khối lượng/thể tích trong quy cách, đ/tấn ÷ 1000.
- Dòng mơ hồ (đơn vị ghi kích thước, thiếu đơn vị) hoặc lệch > 4 lần trung vị nhóm → verified=False kèm lý do.
- Không quy đổi được (vd. sơn bán theo kg, định mức tính lít) → vẫn xem được nhưng không chọn được (unit_price=None).
Hàm thuần (không DB) để test được; script import ghi kết quả vào catalog.materials.
"""

from __future__ import annotations

import hashlib
import re
import unicodedata
from dataclasses import dataclass, field, replace
from decimal import ROUND_HALF_UP, Decimal
from statistics import median

OUTLIER_RATIO = Decimal(4)


def fold(s: str | None) -> str:
    """Chữ thường, bỏ dấu tiếng Việt (đ → d), gộp khoảng trắng: để tìm kiếm không dấu."""
    s = (s or "").replace("đ", "d").replace("Đ", "D")
    s = "".join(c for c in unicodedata.normalize("NFD", s) if unicodedata.category(c) != "Mn")
    return re.sub(r"\s+", " ", s.lower()).strip()


_UNIT_ALIASES = {
    "m2": "m2", "m 2": "m2", "m²": "m2",
    "lít": "lít", "lit": "lít", "l": "lít",
    "kg": "kg", "tấn": "tấn",
    "viên": "viên", "tấm": "tấm",
    "bao": "bao", "lon": "lon", "thùng": "thùng", "hộp": "hộp", "cặp": "cặp", "bộ": "bộ",
    "thanh": "thanh", "m": "m", "mét": "m",
}
_CONTAINERS = {"bao", "lon", "thùng", "hộp", "cặp", "bộ"}


def unit_of(raw: str | None) -> str:
    """'Đồng/lít' → 'lít', 'KG' → 'kg', 'm 2' → 'm2'. Không biết → giữ nguyên (chữ thường)."""
    u = re.sub(r"\s+", " ", (raw or "").strip().lower())
    u = re.sub(r"^(đồng|đ)\s*/\s*", "", u)
    return _UNIT_ALIASES.get(u, u)


_SIZE = re.compile(
    r"(\d+(?:[.,]\d+)?)\s*[x×*]\s*(\d+(?:[.,]\d+)?)(?:\s*[x×*]\s*(\d+(?:[.,]\d+)?))?\s*(mm|cm)?", re.IGNORECASE
)
_QTY = re.compile(r"(\d+(?:[.,]\d+)?)\s*(kg|lít|lit|l)\b", re.IGNORECASE)
_BOX = re.compile(r"(\d+)\s*v(?:iên)?\s*/?\s*(?:hộp)?\s*=\s*(\d+(?:[.,]\d+)?)\s*m\s*2", re.IGNORECASE)


def _dec(s: str) -> Decimal:
    return Decimal(s.replace(",", "."))


@dataclass(frozen=True)
class Size:
    """Kích thước viên / tấm, mm."""

    a: Decimal
    b: Decimal
    t: Decimal | None = None

    @property
    def area_m2(self) -> Decimal:
        return self.a * self.b / Decimal(1_000_000)

    @property
    def label(self) -> str:
        s = f"{self.a.normalize():f}x{self.b.normalize():f}"
        return s + (f"x{self.t.normalize():f}" if self.t else "") + " mm"


def parse_size(*texts: str | None) -> Size | None:
    """'60*60 cm', '600x1200mm', 'Tấm 1220x2440x9mm', 'KT 80*80cm' → mm. Không ghi đơn vị: số ≤ 120 coi là cm (gạch lớn nhất 120x120 cm)."""
    for t in texts:
        m = _SIZE.search(t or "")
        if not m:
            continue
        a, b = _dec(m.group(1)), _dec(m.group(2))
        th = _dec(m.group(3)) if m.group(3) else None
        unit = (m.group(4) or "").lower()
        k = Decimal(10) if unit == "cm" or (not unit and max(a, b) <= 120) else Decimal(1)
        # Độ dày (số thứ 3) giữ mm khi kích thước ghi mm; ghi cm thì đổi cùng hệ số.
        return Size(a * k, b * k, th * k if th else None)
    return None


def parse_qty(text: str | None, unit: str) -> Decimal | None:
    """Khối lượng / thể tích 1 bao|lon|thùng theo đúng `unit` ('kg' | 'lít'): 'Bao 40 Kg' → 40, 'thùng 18L' → 18."""
    for m in _QTY.finditer(text or ""):
        if unit_of(m.group(2)) == unit:
            return _dec(m.group(1))
    return None


@dataclass(frozen=True)
class Category:
    id: str
    name: str
    unit: str
    match: str
    sort: int
    resource_id: str | None = None
    exclude: str | None = None
    document_ids: tuple[str, ...] = ()
    # C1 [3.1]: giữ đơn vị công bố, không quy đổi; mỗi dòng chỉ vào 1 nhóm loại này (theo thứ tự cấu hình).
    keep_unit: bool = False

    @classmethod
    def from_config(cls, c: dict, sort: int) -> Category:
        return cls(
            id=c["id"], name=c["name"], unit=c["unit"], match=c["match"], sort=sort,
            resource_id=c.get("resource_id"), exclude=c.get("exclude"), document_ids=tuple(c.get("documents", ())),
            keep_unit=bool(c.get("keep_unit")),
        )

    def accepts(self, row: PublishedRow) -> bool:
        if self.document_ids and row.document_id not in self.document_ids:
            return False
        text = f"{row.grp or ''} {row.name}".lower()
        return bool(re.search(self.match, text, re.IGNORECASE)) and not (
            self.exclude and re.search(self.exclude, text, re.IGNORECASE)
        )


@dataclass(frozen=True)
class PublishedRow:
    id: int
    document_id: str
    page: int
    grp: str | None
    name: str
    unit: str | None
    spec: str | None
    manufacturer: str | None
    price: Decimal
    # C1 [3.1]: vị trí trong file Excel và ô đơn vị đã phải đọc lại vì bảng gốc lệch ô.
    ref: str | None = None
    unit_fixed: bool = False


@dataclass(frozen=True)
class Material:
    id: str
    category_id: str
    published_price_id: int | None
    document_id: str | None
    page: int | None
    name: str
    brand: str | None
    spec: str | None
    size_label: str | None
    source_unit: str | None
    source_price: Decimal
    unit: str
    # None: không quy đổi được về `unit` → xem được, không chọn được.
    unit_price: Decimal | None
    conversion: str
    vat_included: bool
    verified: bool
    issues: tuple[str, ...] = field(default_factory=tuple)
    source_ref: str | None = None

    @property
    def search(self) -> str:
        return fold(" ".join(x for x in (self.name, self.brand, self.spec, self.size_label) if x))


def _vnd(d: Decimal) -> str:
    return f"{int(d.quantize(Decimal(1), ROUND_HALF_UP)):,}".replace(",", ".")


def _num(d: Decimal) -> str:
    return f"{d.normalize():f}".replace(".", ",")


_GENERIC_MAKER = re.compile(r"^(nhà sản xuất|nsx|\d+\s*kg)$", re.IGNORECASE)


def _brand(manufacturer: str | None) -> str | None:
    m = re.sub(r"\s+", " ", (manufacturer or "")).strip()
    return None if not m or _GENERIC_MAKER.match(m) else m[:80]


def convert(row: PublishedRow, unit: str) -> tuple[Decimal | None, str, list[str]]:
    """Giá dòng công bố → giá theo `unit`. Trả (giá hoặc None, cách quy đổi, vấn đề)."""
    u = unit_of(row.unit)
    p = row.price
    size = parse_size(row.name, row.spec, row.unit)
    if u == unit:
        return p, f"Giá công bố {_vnd(p)} đ/{unit}", []
    if u == "tấn" and unit == "kg":
        return p / 1000, f"{_vnd(p)} đ/tấn ÷ 1.000", []
    if unit == "m2" and u in ("viên", "tấm") and size:
        area = size.area_m2
        return p / area, f"{_vnd(p)} đ/{u} ÷ {_num(area)} m²/{u} ({size.label})", []
    if u in _CONTAINERS:
        # Chỉ chia khi đơn vị là bao/lon/thùng…; đ/kg ≠ đ/lít (cần tỉ trọng) nên KHÔNG quy đổi kg ↔ lít.
        q = parse_qty(f"{row.spec or ''} {row.name}", unit)
        if q:
            return p / q, f"{_vnd(p)} đ/{u or 'đơn vị'} ÷ {_num(q)} {unit}/{u or 'đơn vị'}", []
    if unit == "m2" and (not u or _SIZE.fullmatch(u.replace(" ", ""))):
        # Đơn vị trống hoặc ghi kích thước ("300x600"): bảng gạch thường ghi đ/m² → giả định, cần kiểm.
        return p, f"Giá công bố {_vnd(p)} (đơn vị ghi '{row.unit or ''}', giả định đ/m²)", [
            f"Đơn vị ghi '{row.unit or 'trống'}', đã giả định giá theo m²"
        ]
    return None, f"Giá công bố {_vnd(p)} đ/{row.unit or '?'}", [
        f"Không quy đổi được đơn vị '{row.unit or 'trống'}' sang {unit}"
    ]


def material_id(category_id: str, row: PublishedRow) -> str:
    """Id ổn định qua các lần nhập lại (không dựa vào id tự tăng của published_prices)."""
    key = "|".join([row.document_id, str(row.page), row.name, row.spec or "", row.unit or "", str(row.price)])
    return f"{category_id}:{hashlib.sha1(key.encode('utf-8')).hexdigest()[:10]}"


KNOWN_UNITS = {
    "m", "m2", "m3", "kg", "tấn", "lít", "cái", "bộ", "viên", "bao", "thùng", "lon", "can", "cuộn", "cây", "tấm",
    "hộp", "bóng", "ống", "thanh", "cặp", "tủ", "cột", "bịch", "tuýp",
}


def _keep_unit_materials(rows: list[PublishedRow], categories: list[Category]) -> list[Material]:
    """C1 [3.1]: nhóm giữ đơn vị công bố. Nhóm trộn nhiều loại hàng nên không so trung vị; dòng thiếu đơn vị thì bỏ."""
    out: list[Material] = []
    seen: set[str] = set()
    for row in rows:
        unit = unit_of(row.unit)
        if row.price is None or row.price <= 0 or unit not in KNOWN_UNITS:
            continue
        # Hàng tính theo m2 / m3 mà dưới 1.000 đ là số khác lọt vào ô giá khi đọc PDF ('hệ 60', '1,4m x').
        if unit in {"m2", "m3"} and row.price < 1000:
            continue
        cat = next((c for c in categories if c.accepts(row)), None)
        if cat is None or (mid := material_id(cat.id, row)) in seen:
            continue
        seen.add(mid)
        issues = ("Ô đơn vị trong bảng gốc bị lệch, đã đọc lại",) if row.unit_fixed else ()
        out.append(Material(
            id=mid, category_id=cat.id, published_price_id=row.id, document_id=row.document_id,
            page=None if row.ref else row.page, source_ref=row.ref,
            name=re.sub(r"\s+", " ", row.name).strip(), brand=_brand(row.manufacturer),
            spec=(re.sub(r"\s+", " ", row.spec).strip() or None) if row.spec else None, size_label=None,
            source_unit=row.unit, source_price=row.price, unit=unit, unit_price=row.price,
            conversion=f"Giá công bố {_vnd(row.price)} đ/{unit}", vat_included=False, verified=not issues, issues=issues,
        ))
    return out


def build_materials(rows: list[PublishedRow], categories: list[Category]) -> list[Material]:
    """Dòng công bố của 1 khu vực → vật liệu. Nhóm quy đổi: 1 dòng có thể thuộc nhiều nhóm (gạch ốp lát).
    Dòng không vào nhóm quy đổi nào mới xét nhóm giữ đơn vị."""
    converted = [c for c in categories if not c.keep_unit]
    kept = [c for c in categories if c.keep_unit]
    out = _build_converted(rows, converted)
    rest = [r for r in rows if not any(c.accepts(r) for c in converted)]
    out.extend(_keep_unit_materials(rest, kept))
    return [replace(m, unit_price=m.unit_price.quantize(Decimal(1), ROUND_HALF_UP)) if m.unit_price else m for m in out]


def _build_converted(rows: list[PublishedRow], categories: list[Category]) -> list[Material]:
    out: list[Material] = []
    for cat in categories:
        mats: list[Material] = []
        seen: set[str] = set()
        for row in rows:
            if row.price is None or row.price <= 0 or not cat.accepts(row):
                continue
            mid = material_id(cat.id, row)
            if mid in seen:
                continue
            seen.add(mid)
            price, how, issues = convert(row, cat.unit)
            if row.unit_fixed:
                issues = [*issues, "Ô đơn vị trong bảng gốc bị lệch, đã đọc lại"]
            size = parse_size(row.name, row.spec, row.unit)
            if size and (box := _BOX.search(row.spec or "")):
                per_piece = _dec(box.group(2)) / int(box.group(1))
                if abs(per_piece - size.area_m2) > size.area_m2 * Decimal("0.15"):
                    issues.append(f"Kích thước đọc được ({size.label}) lệch với quy cách hộp ({box.group(0)})")
            mats.append(Material(
                id=mid, category_id=cat.id, published_price_id=row.id, document_id=row.document_id,
                page=None if row.ref else row.page, source_ref=row.ref,
                name=re.sub(r"\s+", " ", row.name).strip(), brand=_brand(row.manufacturer),
                spec=(re.sub(r"\s+", " ", row.spec).strip() or None) if row.spec else None,
                size_label=size.label if size else None, source_unit=row.unit, source_price=row.price,
                unit=cat.unit, unit_price=price, conversion=how, vat_included=False,
                verified=not issues, issues=tuple(issues),
            ))
        out.extend(_flag_outliers(mats, rows_by_id={r.id: r for r in rows}))
    return out


def _flag_outliers(mats: list[Material], rows_by_id: dict[int, PublishedRow]) -> list[Material]:
    """Giá lệch > 4 lần trung vị nhóm: thử 'giá theo cả thùng/bao' (chia quy cách), không được thì gắn cờ."""
    base = [m.unit_price for m in mats if m.unit_price and m.verified]
    if len(base) < 3:
        return mats
    med = Decimal(median(base))
    out = []
    for m in mats:
        if not m.unit_price:
            out.append(m)
            continue
        ratio = m.unit_price / med
        if ratio <= OUTLIER_RATIO and ratio >= 1 / OUTLIER_RATIO:
            out.append(m)
            continue
        row = rows_by_id.get(m.published_price_id or -1)
        q = parse_qty(f"{row.spec or ''} {row.name}", m.unit) if row else None
        if ratio > OUTLIER_RATIO and q and 1 / OUTLIER_RATIO <= (m.unit_price / q) / med <= OUTLIER_RATIO:
            out.append(replace(
                m, unit_price=m.unit_price / q, verified=False,
                conversion=f"{m.conversion}; giá có vẻ theo cả bao/thùng {_num(q)} {m.unit} → ÷ {_num(q)}",
                issues=(*m.issues, f"Đơn vị ghi theo {m.unit} nhưng giá như theo cả bao/thùng ({ratio:.1f}× trung vị nhóm), đã chia {_num(q)}"),
            ))
        else:
            how = f"cao gấp {ratio:.1f} lần" if ratio > 1 else f"thấp hơn {1 / ratio:.0f} lần so với"
            out.append(replace(m, verified=False, issues=(*m.issues, f"Giá {how} trung vị nhóm, cần kiểm (có thể ghi nhầm đơn vị)")))
    return out


def search(
    materials: list[Material],
    *,
    q: str | None = None,
    category_id: str | None = None,
    category_ids: set[str] | None = None,
    brand: str | None = None,
    size: str | None = None,
    price_min: Decimal | None = None,
    price_max: Decimal | None = None,
    selectable_only: bool = False,
    document_ids: set[str] | None = None,
) -> list[Material]:
    """Lọc + sắp xếp: đã kiểm chứng trước, rồi giá tăng dần. `q` không dấu, mọi từ phải có mặt."""
    words = fold(q).split() if q else []
    res = []
    for m in materials:
        if document_ids is not None and m.document_id not in document_ids:
            continue
        if category_id and m.category_id != category_id:
            continue
        if category_ids is not None and m.category_id not in category_ids:
            continue
        if brand and fold(m.brand) != fold(brand):
            continue
        if size and m.size_label != size:
            continue
        if selectable_only and m.unit_price is None:
            continue
        if price_min is not None and (m.unit_price is None or m.unit_price < price_min):
            continue
        if price_max is not None and (m.unit_price is None or m.unit_price > price_max):
            continue
        if words and not all(w in m.search for w in words):
            continue
        res.append(m)
    return sorted(res, key=lambda m: (not m.verified, m.unit_price is None, m.unit_price or 0, m.name))
