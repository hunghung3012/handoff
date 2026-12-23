"""C8: đọc đơn vị, quy cách từ tên món và tính giá tham khảo cho mục "Thị trường".

Kết quả tìm trên mạng chỉ có tên món và một con số, không nói đó là giá một tấm hay một m². Module này đọc bằng quy tắc,
không dùng AI, và KHÔNG đoán: đọc không ra thì `unit_clear = False`, món đó không vào khoảng giá tham khảo.
Giá Thị trường chỉ để tham khảo, không đi vào /quote/calc.
"""

from __future__ import annotations

import re
import unicodedata
from collections import defaultdict
from decimal import ROUND_HALF_UP, Decimal
from statistics import median, median_low

from pydantic import BaseModel, Field

from .materials import OUTLIER_RATIO, Size

JUNK_UPTO = 1000  # shop ghi 1 đ, 175 đ, 1.000 đ: giá giả, không tự nhân lên 1.000
MIN_SELLERS = 3
_MIN_SIDE, _MAX_SIDE = Decimal(50), Decimal(6000)  # mm


class MarketItem(BaseModel):
    id: str
    title: str = Field(max_length=500)
    price_vnd: int = Field(ge=0)
    seller: str = Field(default="", max_length=200)


class AnalyzeRequest(BaseModel):
    items: list[MarketItem] = Field(max_length=100)


class ItemAnalysis(BaseModel):
    id: str
    sold_by: str | None = None  # tấm | viên | m2 | bao | thùng | bộ | …; None = chưa rõ
    unit_clear: bool = False
    spec: str | None = None  # "1,22 × 2,44 m · dày 2,6 mm", "25 kg"
    price_per_m2: int | None = None
    # Giá theo từng đơn vị đọc được ({"tấm": 320000, "m2": 107500}), để form "Lưu" điền đúng giá của đơn vị đang chọn.
    unit_prices: dict[str, int] = Field(default_factory=dict)


class ReferenceRange(BaseModel):
    min: int
    max: int
    sold_by: str
    spec: str
    sellers: int


class AnalyzeResponse(BaseModel):
    items: list[ItemAnalysis]
    reference_range: ReferenceRange | None = None


_N = r"(\d+(?:[.,]\d+)?)(?:\s*(mm|cm|m)(?![^\W_]))?"  # "60 mờ" không phải 60 m
_DIM = re.compile(rf"(?<![\d.,]){_N}\s*[x×*]\s*{_N}(?:\s*[x×*]\s*{_N})?(?![\d²])", re.IGNORECASE)
_M2 = r"m\s?(?:2|²)(?!\d)"
# "giá theo m2", "250.000đ/m2", "/m2"; không nhận "10 viên/m2", "1,5 kg/m2", "2,9 m2/tấm".
_PER_M2 = re.compile(
    rf"(?:theo|giá|giá\s*1|đ|vnđ|vnd|đồng|000|\dk)\s*/?\s*{_M2}(?!\s*/)|(?<!viên)(?<!tấm)(?<!kg)(?<!lít)(?<!lit)(?<!\dl)(?<!\dg)\s?/\s*{_M2}",
    re.IGNORECASE,
)
_PER_PIECE = re.compile(r"(?:đ|vnđ|vnd|đồng|000|\dk|giá)\s*(?:/|1|một)\s*(tấm|viên|miếng|thanh|cây|bộ|cái|cuộn|hộp|thùng|bao)\b", re.IGNORECASE)
_PACK = re.compile(r"\b(combo|set|bộ|lốc|cuộn)\b|\b(?:[2-9]|\d{2,})\s*(?:tấm|viên|miếng)\b(?!\s*/)", re.IGNORECASE)
_QTY = re.compile(r"(?<![\d.,])(\d+(?:[.,]\d+)?)\s*(kg|kí|ký|lít|lit|l)\b", re.IGNORECASE)
_LIQUID = re.compile(r"\b(sơn|keo|bột|vữa|xi măng|chống thấm|dung dịch|silicone|phụ gia)\b", re.IGNORECASE)
_SHEET = re.compile(r"\b(tấm|ván|kính|xốp dán|giấy dán|miếng)\b", re.IGNORECASE)
_BY_AREA = re.compile(r"\b(gạch|sàn|đá|thảm)\b", re.IGNORECASE)  # chợ thường ghi giá theo m², cũng có shop ghi theo viên
_LONG = re.compile(r"\b(thanh|ống|nẹp|phào|len|dây|cáp|thép hộp|cây)\b", re.IGNORECASE)
_WHOLE = re.compile(r"\b(bồn cầu|bệt|xí bệt|chậu|lavabo|vòi|sen tắm|bóng đèn|đèn|quạt|máy|bồn tắm|bồn nước|công tắc|ổ cắm|aptomat)\b", re.IGNORECASE)


def _dec(s: str) -> Decimal:
    return Decimal(s.replace(",", "."))


def _fmt(d: Decimal) -> str:
    return f"{d.normalize():f}".replace(".", ",")


def read_size(title: str) -> Size | None:
    """'1220x2440x2.6mm', '1,22x2,44m', '60x60' (gạch, cm) → mm, cạnh nhỏ trước. None khi không chắc là khổ tấm / viên.

    Khác `materials.parse_size` (đọc công bố giá Sở XD): tên món trên mạng ghi cả mét, để đơn vị ở từng số, và lẫn tiết
    diện dây, thép hộp ('2x2.5 mm').
    """
    if _LONG.search(title) and not _SHEET.search(title):
        return None
    for m in _DIM.finditer(title):
        nums = [_dec(m.group(i)) for i in (1, 3, 5) if m.group(i)]
        units = [(m.group(i) or "").lower() for i in (2, 4, 6)][: len(nums)]
        last = units[-1]
        big = max(nums)
        if not last and not any(units):
            if all(Decimal(10) <= n <= 120 for n in nums[:2]):
                last = "cm"
            elif sum(n >= 200 for n in nums) >= 2 or (big >= 200 and min(nums[:2]) >= 50):
                last = "mm"
            elif all(Decimal("0.3") <= n <= 4 for n in nums[:2]) and any(n % 1 for n in nums[:2]):
                last = "m"
            else:
                continue
        fallback = last or next(u for u in reversed(units) if u)
        k = {"mm": Decimal(1), "cm": Decimal(10), "m": Decimal(1000)}
        mm = [n * k[u or fallback] for n, u in zip(nums, units, strict=True)]
        # '60x60x1 cm', '1,22x2,44x3mm' (hai cạnh ghi mét, chỉ độ dày ghi mm)
        if len(mm) == 3 and fallback == "mm" and max(nums[:2]) <= 4 and not any(units[:2]):
            mm[:2] = [n * 1000 for n in nums[:2]]
        thick = None
        if len(mm) == 3:
            thick = min(mm)
            mm.remove(thick)
            if thick >= _MIN_SIDE:  # vật khối (bồn, gạch xây), không phải tấm
                continue
        a, b = sorted(mm)
        # Gạch ghi nhầm '60x60 mm' cũng bỏ: không biết là 6 cm hay 60 cm.
        if a < _MIN_SIDE or b > _MAX_SIDE or (fallback == "mm" and b <= 120):
            continue
        return Size(a, b, thick)
    return None


def _size_label(s: Size) -> str:
    if s.b > 1200:
        return f"{_fmt(s.a / 1000)} × {_fmt(s.b / 1000)} m"
    return f"{_fmt(s.a / 10)} × {_fmt(s.b / 10)} cm"


def _qty(title: str) -> tuple[str, str] | None | bool:
    """('bao', '25 kg'); None = tên không ghi; False = ghi nhiều cỡ nên không biết giá của cỡ nào."""
    found = {(_dec(m.group(1)), "kg" if m.group(2).lower() in ("kg", "kí", "ký") else "lít") for m in _QTY.finditer(title)}
    found = {f for f in found if f[0] > 0}
    if not found:
        return None
    if len({u for _, u in found}) < len(found):
        return False
    n, unit = min(found, key=lambda f: f[1])
    word = re.search(r"\b(bao|thùng|lon|hộp|xô|can|gói|tuýp|chai|bộ)\b(?!\s*(?:nhiêu|gồm|bì))", title, re.IGNORECASE)
    default = ("bao" if n >= 10 else "gói") if unit == "kg" else ("thùng" if n >= 10 else "lon")
    return (word.group(1).lower() if word else default), f"{_fmt(n)} {unit}"


def _analyze_item(it: MarketItem) -> tuple[ItemAnalysis, tuple[str, str] | None]:
    """Kết quả 1 món + khoá nhóm (đơn vị, quy cách); khoá None = không vào khoảng giá tham khảo."""
    t = re.sub(r"\s+", " ", unicodedata.normalize("NFC", it.title))
    size = read_size(t)
    label = _size_label(size) if size else None
    spec = label
    if size and size.t:
        spec = f"{label} · dày {_fmt(size.t)} mm"
    out = ItemAnalysis(id=it.id, spec=spec)
    if it.price_vnd <= JUNK_UPTO:
        return out, None

    def clear(sold_by: str, spec_key: str | None, per_m2: Decimal | None = None):
        out.sold_by, out.unit_clear = sold_by, True
        out.unit_prices[sold_by] = it.price_vnd
        if per_m2 is not None:  # ước tính nên làm tròn tới 100 đ
            out.price_per_m2 = int((per_m2 / 100).quantize(Decimal(1), ROUND_HALF_UP)) * 100
            out.unit_prices["m2"] = out.price_per_m2
        return out, (sold_by, spec_key) if spec_key else None

    def packed(q: tuple[str, str]):
        out.spec = q[1]
        n, unit = q[1].split(" ")
        out.unit_prices[unit] = int((price / _dec(n)).quantize(Decimal(1), ROUND_HALF_UP))
        return clear(*q)

    price = Decimal(it.price_vnd)
    if _PER_M2.search(t):
        out.price_per_m2 = it.price_vnd
        return clear("m2", label)
    sheet, liquid, area = _SHEET.search(t), _LIQUID.search(t), _BY_AREA.search(t)
    if sheet and area and area.start() < sheet.start():
        sheet = None  # 'Sàn gỗ … (12 tấm)' là sàn, 'Tấm ốp giả gạch' là tấm
    if liquid and not (sheet and size):
        q = _qty(t)
        if q is False:
            return out, None
        if q:
            return packed(q)
    piece = _PER_PIECE.search(t)
    pack = _PACK.search(t)
    # Gạch, sàn ghi '12 thanh/hộp' là quy cách đóng gói, chưa chắc giá là giá một hộp.
    if pack and not piece and (pack.group(1) or sheet or not area):
        return clear("bộ", None)
    if piece:
        unit = piece.group(1).lower()
        flat = size is not None and unit in ("tấm", "viên", "miếng")
        return clear(unit, label if flat else None, price / size.area_m2 if flat else None)
    if _LONG.search(t) and not sheet:
        return out, None
    if _WHOLE.search(t) and not sheet:
        return clear("cái", None)
    if sheet and size:
        return clear("tấm", label, price / size.area_m2)
    # Gạch, sàn, đá có cỡ nhưng không ghi giá theo viên hay m²: để người xem tự hỏi shop.
    if not area:
        q = _qty(t)
        if q:
            return packed(q)
    return out, None


def analyze(req: AnalyzeRequest) -> AnalyzeResponse:
    """Phân tích từng món + 1 khoảng giá của nhóm cùng đơn vị, cùng quy cách có nhiều nơi bán nhất (≥ 3 nơi)."""
    items: list[ItemAnalysis] = []
    groups: dict[tuple[str, str], dict[str, list[int]]] = defaultdict(lambda: defaultdict(list))
    for it in req.items:
        a, key = _analyze_item(it)
        items.append(a)
        if key and it.seller.strip():
            groups[key][it.seller.strip().casefold()].append(it.price_vnd)

    best: ReferenceRange | None = None
    for (sold_by, spec), sellers in groups.items():
        # Mỗi nơi bán 1 giá: giá giữa trong các món cùng cỡ của nơi đó (giá có thật, không lấy trung bình).
        prices = [Decimal(median_low(p)) for p in sellers.values()]
        mid = median(prices)
        kept = [p for p in prices if mid / OUTLIER_RATIO <= p <= mid * OUTLIER_RATIO]
        if len(kept) >= MIN_SELLERS and (best is None or len(kept) > best.sellers):
            best = ReferenceRange(min=int(min(kept)), max=int(max(kept)), sold_by=sold_by, spec=spec, sellers=len(kept))
    return AnalyzeResponse(items=items, reference_range=best)
