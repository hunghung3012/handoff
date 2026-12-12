"""Đo THẬT bằng MoGe-2 trên ảnh phòng thực nghiệm phong2 (thước: 2.73 × 2.42 × 2.27 m).

Chỉ chạy khi MEASURER=moge (trong .env hoặc biến môi trường; cần uv sync --extra ml, model trong cache
HuggingFace) và có ảnh:  uv run pytest -m slow -s
Thư mục ảnh đổi bằng biến PHONG2_DIR.
"""

import os
from pathlib import Path

import pytest

from vision.config import Settings

PHONG2 = Path(os.environ.get("PHONG2_DIR", r"D:\GraduationProject\DATN\room_measure\picture-test\phong2"))
GT = (2.73, 2.42, 2.27)

pytestmark = [
    pytest.mark.slow,
    pytest.mark.skipif(Settings().measurer != "moge", reason="chỉ chạy khi MEASURER=moge"),
    pytest.mark.skipif(not (PHONG2 / "IMG_5111.HEIC").exists(), reason=f"không có ảnh ở {PHONG2}"),
]


def test_phong2_pair_5111_5114_known_length_under_2pct():
    from vision.config import get_settings
    from vision.measure import MoGeMeasurer
    from vision.models import MeasureRequest

    st = get_settings()
    m = MoGeMeasurer(st.moge_model, Path(st.moge_cache_dir) if st.moge_cache_dir else None,
                     revision=st.moge_revision)
    r = m.measure(
        MeasureRequest(
            photos=[str(PHONG2 / "IMG_5111.HEIC"), str(PHONG2 / "IMG_5114.HEIC")],
            scale={"known_length_m": 2.73, "known_side": "dai"},
        )
    )
    errs = [abs(v - g) / g * 100 for v, g in zip((r.length_m, r.width_m, r.height_m), GT)]
    print(f"\nphong2 5111+5114: {r.length_m} × {r.width_m} × {r.height_m} m, sai số %: "
          f"{[round(e, 2) for e in errs]} ({r.scale_how})")
    assert max(errs) < 2.0, errs
