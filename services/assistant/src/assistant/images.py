"""Ảnh minh hoạ vật liệu và chỉnh ảnh phòng qua API images/edits."""

from __future__ import annotations

import base64
import io
from abc import ABC, abstractmethod
from pathlib import Path
from typing import Literal

import httpx
from PIL import Image, ImageDraw, ImageFont

from .config import Settings, get_settings
from .models import ImageData, ImageRequest, ImageResponse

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


class ImageGenError(Exception):
    """C5 [2]: lỗi có mã và thông báo an toàn để trả cho gateway."""

    def __init__(self, code: Literal["unavailable", "timeout", "rejected"], detail: str):
        self.code = code
        super().__init__(detail)


def build_prompt(req: ImageRequest) -> str:
    """C5 [2]: ghép tạm từ các lựa chọn trong phòng, bước [3] thay bằng mẫu có phiên bản."""
    materials = [
        f"{SURFACE_VI[item.surface]}: {item.material_name} {item.description}".strip()
        for item in req.surfaces
    ]
    furniture = "Giữ nguyên toàn bộ nội thất."
    if req.furniture.mode == "remove_all":
        furniture = "Bỏ toàn bộ nội thất để phòng trống."
    elif req.furniture.mode == "keep_some":
        furniture = "Chỉ giữ các món nội thất sau: " + ", ".join(req.furniture.keep)
    return "\n".join([
        "Chỉ thay vật liệu trong ảnh phòng đầu tiên. Giữ nguyên khung phòng, góc chụp và ánh sáng.",
        *materials, furniture,
    ])


def _upload(image: ImageData, name: str) -> tuple[str, bytes, str]:
    """C5 [2]: giải mã trước khi gửi multipart, dùng tên file do assistant đặt."""
    try:
        data = base64.b64decode(image.data_b64, validate=True)
        if not data:
            raise ValueError
    except ValueError as exc:
        raise ImageGenError("rejected", "Dữ liệu ảnh không hợp lệ. Vui lòng chọn lại ảnh.") from exc
    return f"{name}.{image.mime.split('/')[1]}", data, image.mime


class OpenAIImageEditGenerator(ImageGenerator):
    """C5 [2]: gọi trực tiếp nguồn ảnh đã chọn, không dùng chuỗi dự phòng của chat."""

    def __init__(self, base_url: str, api_key: str, model: str, *, name: str = "cockpit",
                 timeout_s: float = 180):
        self.name = name
        self.url = f"{base_url.rstrip('/')}/images/edits"
        self.api_key = api_key
        self.model = model
        self.timeout_s = timeout_s

    def generate(self, req: ImageRequest) -> ImageResponse:
        """C5 [2]: gửi ảnh phòng đầu tiên, đọc đúng một ảnh base64 từ kết quả."""
        if req.changes or req.base_image is not None:
            raise ImageGenError("rejected", "Chưa hỗ trợ chỉnh tiếp ảnh đã tạo.")
        if req.room_photo is None:
            raise ImageGenError("rejected", "Vui lòng chọn ảnh phòng để tạo ảnh minh hoạ.")
        if not self.api_key.strip():
            raise ImageGenError("unavailable", "Chưa cấu hình khoá cho dịch vụ tạo ảnh.")

        # ImageEdit.parse_request của bridge dùng tên trường đơn cho ảnh phòng.
        field = "image" if self.name == "bridge" else "image[]"
        files = [(field, _upload(req.room_photo, "room"))]
        # Bridge (bật tay) chỉ nhận 1 ảnh: bỏ ảnh mẫu, câu lệnh vẫn có tên + mô tả vật liệu.
        for index, surface in enumerate(req.surfaces if self.name != "bridge" else [], 1):
            if surface.swatch:
                files.append(("image[]", _upload(surface.swatch, f"swatch-{index}")))
        fields = {"model": self.model, "prompt": build_prompt(req), "size": "auto", "n": "1"}
        headers = {"Authorization": f"Bearer {self.api_key}"}
        try:
            with httpx.Client(timeout=self.timeout_s) as client:
                response = client.post(self.url, headers=headers, data=fields, files=files)
        except httpx.TimeoutException as exc:
            raise ImageGenError("timeout", "Tạo ảnh quá thời gian chờ. Vui lòng thử lại.") from exc
        except httpx.RequestError as exc:
            raise ImageGenError("unavailable", "Không kết nối được dịch vụ tạo ảnh. Vui lòng thử lại.") from exc

        if response.status_code in (408, 504):
            raise ImageGenError("timeout", "Tạo ảnh quá thời gian chờ. Vui lòng thử lại.")
        if response.is_client_error and response.status_code not in (401, 403, 404, 429):
            raise ImageGenError("rejected", "Dịch vụ từ chối yêu cầu tạo ảnh. Vui lòng kiểm tra ảnh và vật liệu.")
        if not response.is_success:
            raise ImageGenError("unavailable", "Dịch vụ tạo ảnh tạm thời không khả dụng. Vui lòng thử lại.")
        try:
            image_b64 = response.json()["data"][0]["b64_json"]
            if not isinstance(image_b64, str) or not base64.b64decode(image_b64, validate=True):
                raise ValueError
        except (KeyError, IndexError, TypeError, ValueError) as exc:
            raise ImageGenError("unavailable", "Dịch vụ tạo ảnh trả về dữ liệu không hợp lệ.") from exc
        return ImageResponse(
            image_b64=image_b64, generator=self.name, placeholder=False,
            caption="Ảnh AI minh hoạ, màu và vân vật liệu thực tế có thể khác.",
        )


def create_image_generator(kind: str, settings: Settings | None = None) -> ImageGenerator:
    """C5 [2]: chọn chính xác nguồn ảnh theo IMAGE_GENERATOR."""
    if kind == "placeholder":
        return PlaceholderImageGenerator()
    s = settings or get_settings()
    if kind == "cockpit":
        return OpenAIImageEditGenerator(s.cockpit_base_url, s.cockpit_api_key, s.cockpit_image_model,
                                        timeout_s=s.image_timeout_s)
    if kind == "bridge":
        return OpenAIImageEditGenerator(s.ai_bridge_base_url, s.internal_key, "gpt-image-2",
                                        name=kind, timeout_s=s.image_timeout_s)
    raise ValueError(f"Không có IMAGE_GENERATOR '{kind}'")
