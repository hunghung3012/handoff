"""D3: số viên gạch lát sàn theo sơ đồ cắt (thay hệ số hao hụt chung của định mức).

Phòng chữ nhật D × R (m), viên a × b (mm), lát thẳng hàng từ 1 góc, mạch bỏ qua:
- Mỗi trục: n viên nguyên + 1 dải cạnh rộng r (nếu dư). Viên cắt cho dải cạnh rộng r được floor(a / r) mảnh
  (tận dụng phần thừa cho dải cạnh khác cùng trục), không ghép mảnh nhỏ hơn r.
- Mảnh góc (dư cả 2 trục): 1 viên.
- Thử cả 2 hướng đặt viên (xoay 90°), lấy hướng ít viên hơn.
Kết quả: số viên phải mua, m² gạch mua (= số viên × diện tích viên), % hao hụt so với diện tích sàn.
Chưa tính: vỡ khi vận chuyển / thi công, lát chéo, phòng không chữ nhật, mạch rộng. Chỉ dùng cho sàn.
"""

from __future__ import annotations

from dataclasses import dataclass
from decimal import ROUND_CEILING, ROUND_HALF_UP, Decimal

from .materials import Size

MM_PER_M = Decimal(1000)
MIN_PIECE_MM = Decimal(10)  # phần dư < 1 cm coi như khít (mạch / chân tường che), không cắt


@dataclass(frozen=True)
class TilePlan:
    tiles: int
    tile_label: str
    full_tiles: int
    cut_tiles: int
    purchased_m2: Decimal
    floor_m2: Decimal
    waste_pct: Decimal
    rotated: bool

    def note(self) -> str:
        return (
            f"Theo sơ đồ cắt: {self.tiles} viên {self.tile_label} ({self.full_tiles} nguyên, {self.cut_tiles} cắt) "
            f"= {self.purchased_m2.normalize():f} m², hao hụt {self.waste_pct}%"
        )


def _axis(length_mm: Decimal, tile_mm: Decimal) -> tuple[int, Decimal]:
    """(số viên nguyên, phần dư mm) trên 1 trục; dư < MIN_PIECE_MM coi như khít."""
    n = int(length_mm // tile_mm)
    r = length_mm - n * tile_mm
    return (n, Decimal(0)) if r < MIN_PIECE_MM else (n, r)


def _pieces_per_tile(tile_mm: Decimal, piece_mm: Decimal) -> int:
    return max(1, int(tile_mm // piece_mm))


def _ceil_div(a: int, b: int) -> int:
    return -(-a // b)


def _count(length_mm: Decimal, width_mm: Decimal, a: Decimal, b: Decimal) -> tuple[int, int, int]:
    """Viên a theo chiều dài, b theo chiều rộng → (tổng, nguyên, cắt)."""
    nl, rl = _axis(length_mm, a)
    nw, rw = _axis(width_mm, b)
    full = nl * nw
    cut = 0
    if rl:  # dải cạnh cuối chiều dài: nw mảnh rộng rl (cắt từ cạnh a)
        cut += _ceil_div(nw, _pieces_per_tile(a, rl))
    if rw:  # dải cạnh cuối chiều rộng: nl mảnh rộng rw (cắt từ cạnh b)
        cut += _ceil_div(nl, _pieces_per_tile(b, rw))
    if rl and rw:
        cut += 1
    return full + cut, full, cut


def cutting_plan(length_m: Decimal, width_m: Decimal, size: Size) -> TilePlan:
    if length_m <= 0 or width_m <= 0:
        raise ValueError("Kích thước phòng phải > 0")
    L, W = length_m * MM_PER_M, width_m * MM_PER_M
    normal = _count(L, W, size.a, size.b)
    rotated = _count(L, W, size.b, size.a)
    rot = rotated[0] < normal[0]
    total, full, cut = rotated if rot else normal
    floor_m2 = length_m * width_m
    purchased = (Decimal(total) * size.area_m2).quantize(Decimal("0.0001"), rounding=ROUND_CEILING)
    waste = ((purchased - floor_m2) * 100 / floor_m2).quantize(Decimal("0.1"), rounding=ROUND_HALF_UP)
    label = f"{size.a.normalize():f}x{size.b.normalize():f} mm"
    return TilePlan(tiles=total, tile_label=label, full_tiles=full, cut_tiles=cut, purchased_m2=purchased,
                    floor_m2=floor_m2, waste_pct=waste, rotated=rot)
