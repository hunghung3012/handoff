"""Hàm thuần (không DB, không pandas) để test được: đọc số giá, chuẩn hoá đơn vị, tóm tắt giá."""

from __future__ import annotations

import math
import re
import statistics
from decimal import ROUND_HALF_UP, Decimal

_THOUSANDS = re.compile(r"^\d{1,3}([.,]\d{3})+$")
_PLAIN = re.compile(r"^\d+$")


def parse_price(raw: str | None) -> Decimal | None:
    """Giá trong bảng công bố: '1,350,000' | '77.000' | '7 ,963' | '1 0,800' → Decimal. Không đọc được → None.

    PDF tách ô làm chen khoảng trắng vào giữa số, và dùng lẫn ',' '.' làm dấu phân cách hàng nghìn.
    Giá đồng không có phần lẻ nên chỉ chấp nhận dạng nhóm 3 chữ số.
    """
    if not raw:
        return None
    s = re.sub(r"\s+", "", raw)
    if _PLAIN.match(s):
        return Decimal(s)
    if _THOUSANDS.match(s):
        return Decimal(re.sub(r"[.,]", "", s))
    return None


def norm_unit(u: str | None) -> str:
    return re.sub(r"\s+", " ", (u or "").strip().lower())


def grade_of(v: object) -> str | None:
    """Bậc thợ '3,5/7'. Ô trống (None, NaN của pandas) → None."""
    if v is None or (isinstance(v, float) and math.isnan(v)):
        return None
    s = str(v).strip()
    return s or None


def quantile(sorted_vals: list[Decimal], q: float) -> Decimal:
    """Phân vị nội suy tuyến tính (như numpy 'linear')."""
    if len(sorted_vals) == 1:
        return sorted_vals[0]
    pos = Decimal(str(q)) * (len(sorted_vals) - 1)
    lo = int(pos)
    hi = min(lo + 1, len(sorted_vals) - 1)
    frac = pos - lo
    return sorted_vals[lo] + (sorted_vals[hi] - sorted_vals[lo]) * frac


def summarize(values: list[Decimal], outlier_ratio: Decimal = Decimal(4)) -> dict:
    """Khoảng giá từ nhiều sản phẩm cùng loại trong công bố.

    - Bỏ giá lệch quá `outlier_ratio` lần so với trung vị (thường là giá theo thùng/hộp ghi nhầm đơn vị).
    - min = phân vị 10, median = trung vị, max = phân vị 90 (không lấy cực trị: hàng cao cấp/rẻ bất thường).
    Trả {min, median, max (đồng, làm tròn), kept, dropped}.
    """
    if not values:
        raise ValueError("không có giá")
    med = Decimal(str(statistics.median(values)))
    kept = sorted(v for v in values if med / outlier_ratio <= v <= med * outlier_ratio)
    dropped = len(values) - len(kept)
    r = lambda x: x.quantize(Decimal(1), rounding=ROUND_HALF_UP)
    return {
        "min": r(quantile(kept, 0.1)),
        "median": r(Decimal(str(statistics.median(kept)))),
        "max": r(quantile(kept, 0.9)),
        "kept": len(kept),
        "dropped": dropped,
    }
