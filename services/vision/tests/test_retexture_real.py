"""Retexture THẬT bằng MoGe-2 trên ảnh phòng phong2 (giống test_moge_real: chỉ chạy khi MEASURER=moge).

uv run pytest -m slow -s
"""

import os
from pathlib import Path

import pytest

from vision.config import Settings

PHONG2 = Path(os.environ.get("PHONG2_DIR", r"D:\GraduationProject\DATN\room_measure\picture-test\phong2"))

pytestmark = [
    pytest.mark.slow,
    pytest.mark.skipif(Settings().retexturer_kind != "moge", reason="chỉ chạy khi MEASURER/RETEXTURER=moge"),
    pytest.mark.skipif(not (PHONG2 / "IMG_5111.HEIC").exists(), reason=f"không có ảnh ở {PHONG2}"),
]


def test_phong2_5111_pastes_wall_and_ceiling():
    from vision.config import get_settings
    from vision.models import RetextureRequest
    from vision.retexture import get_retexturer
    from vision.textures import get_library

    st = get_settings()
    r = get_retexturer("moge", get_library(st.textures_dir)).retexture(
        RetextureRequest(photo=str(PHONG2 / "IMG_5111.HEIC"), surfaces={"wall": "P02", "ceiling": "T01"})
    )
    cov = {a.surface: a.coverage_pct for a in r.applied}
    print(f"\nphong2 5111: {r.width}x{r.height}, phủ %: {cov}")
    # Đo 2026-12-16: tường 44.3%, trần 19.0%.
    assert cov["wall"] > 30 and cov["ceiling"] > 10
