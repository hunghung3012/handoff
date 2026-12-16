"""Ảnh minh hoạ phòng với vật liệu đã chọn. Interface để thay bằng bộ sinh ảnh thật (retexture / AI) sau."""

from __future__ import annotations

import base64
import io
from abc import ABC, abstractmethod
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

from .models import ImageRequest, ImageResponse

SURFACE_VI = {"floor": "Sàn", "wall": "Tường", "ceiling": "Trần"}
FONT_CANDIDATES = [
    "C:/Windows/Fonts/arial.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    "/System/Library/Fonts/Supplemental/Arial.ttf",
]


class ImageGenerator(ABC):
    name: str

    @abstractmethod
    def generate(self, req: ImageRequest) -> ImageResponse: ...


def _font(size: int):
    for f in FONT_CANDIDATES:
        if Path(f).exists():
            return ImageFont.truetype(f, size)
    return ImageFont.load_default(size=size)


class PlaceholderImageGenerator(ImageGenerator):
    """TẠM (hung chốt 2026-12-16): chưa sinh ảnh thật, trả ảnh tổng hợp liệt kê vật liệu để test luồng gửi ảnh."""

    name = "placeholder"

    def generate(self, req: ImageRequest) -> ImageResponse:
        rooms = {r.id: r.name for r in req.context.rooms}
        img = Image.new("RGB", (1024, 768), (236, 240, 245))
        d = ImageDraw.Draw(img)
        d.rectangle([0, 0, 1024, 110], fill=(33, 98, 196))
        d.text((40, 28), "Ảnh minh hoạ (tạm thời)", font=_font(40), fill="white")
        d.text((40, 130), req.context.project_name, font=_font(30), fill=(30, 30, 30))
        y = 190
        for it in req.proposal[:12]:
            name = req.material_names.get(it.material_id, it.material_id)
            line = f"• {rooms.get(it.room_id, it.room_id)} · {SURFACE_VI.get(it.surface, it.surface)}: {name}"
            d.text((40, y), line[:80], font=_font(24), fill=(40, 40, 40))
            y += 40
        d.text((40, 712), "Ảnh thật sẽ dùng xem trước vật liệu / AI sinh ảnh ở bản sau.", font=_font(20), fill=(110, 110, 110))
        buf = io.BytesIO()
        img.save(buf, format="PNG")
        return ImageResponse(
            image_b64=base64.b64encode(buf.getvalue()).decode(), generator=self.name, placeholder=True,
            caption="Ảnh minh hoạ tạm thời (chưa phải ảnh sinh từ phòng thật)",
        )


def create_image_generator(kind: str) -> ImageGenerator:
    if kind == "placeholder":
        return PlaceholderImageGenerator()
    raise ValueError(f"Không có IMAGE_GENERATOR '{kind}'")
