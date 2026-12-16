"""D3: số viên gạch theo sơ đồ cắt."""

from decimal import Decimal

import pytest

from estimator.materials import Size, parse_size
from estimator.tiling import cutting_plan

S60 = Size(Decimal(600), Decimal(600))


def test_exact_fit_has_no_waste():
    p = cutting_plan(Decimal("3.6"), Decimal("2.4"), S60)
    assert (p.tiles, p.full_tiles, p.cut_tiles) == (24, 24, 0)
    assert p.waste_pct == Decimal("0.0")


def test_room_4x3_with_60x60():
    # 4,0 m = 6 viên + dư 400 mm (mỗi viên chỉ cắt được 1 mảnh 400); 3,0 m = 5 viên khít.
    p = cutting_plan(Decimal(4), Decimal(3), S60)
    assert (p.full_tiles, p.cut_tiles, p.tiles) == (30, 5, 35)
    assert p.purchased_m2 == Decimal("12.6") and p.waste_pct == Decimal("5.0")


def test_small_remainder_reuses_offcuts():
    # 2,73 × 2,42 (phong2): dư 330 mm (1 mảnh/viên) và 20 mm (30 mảnh/viên) + 1 góc.
    p = cutting_plan(Decimal("2.73"), Decimal("2.42"), S60)
    assert (p.full_tiles, p.cut_tiles) == (16, 4 + 1 + 1)
    assert p.tiles == 22


def test_rectangular_tile_picks_better_orientation():
    plank = parse_size("15x80")  # cm → 150 x 800 mm
    p = cutting_plan(Decimal("3.2"), Decimal("1.5"), plank)
    assert p.tiles == 40 and p.waste_pct == Decimal("0.0") and p.rotated is True
    q = cutting_plan(Decimal("1.5"), Decimal("3.2"), plank)  # phòng xoay → viên theo hướng gốc
    assert q.tiles == 40 and q.rotated is False


def test_rejects_bad_room():
    with pytest.raises(ValueError):
        cutting_plan(Decimal(0), Decimal(3), S60)
