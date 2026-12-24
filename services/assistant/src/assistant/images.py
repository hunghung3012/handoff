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
from .prompts import RoomPrompts, room_prompts
from .room_retexture import safe_label, valid_changes
from .scope_guard import room_edit_allowed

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
        # C5 [3]: kiểm tra cả payload mới khi thử luồng bằng ảnh giữ chỗ.
        if req.inspect or req.room_photo or req.surfaces or req.furniture.keep or req.base_image or req.changes:
            build_prompt(req)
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


def build_prompt(req: ImageRequest, prompts: RoomPrompts | None = None, *, with_swatches: bool = True) -> str:
    """C5 [3, 3b]: chỉ điền lựa chọn đã kiểm vào mẫu, không đọc hội thoại."""
    prompts = prompts or room_prompts(Path(get_settings().prompts_dir))
    room = req.inspect
    if not room:
        raise ImageGenError("rejected", "Cần kiểm tra ảnh phòng trước khi tạo ảnh.")
    if not room.is_room:
        raise ImageGenError("rejected", "Ảnh không phải ảnh phòng")
    catalog = {(p.surface, req.material_names.get(p.material_id)) for p in req.proposal}
    if any((item.surface, item.material_name) not in catalog for item in req.surfaces):
        raise ImageGenError("rejected", "Bề mặt hoặc vật liệu không có trong danh sách đã chốt.")
    keep = req.furniture.keep
    if any(item not in room.furniture or not safe_label(item) for item in keep):
        raise ImageGenError("rejected", "Món nội thất đã chọn không có trong ảnh phòng.")
    if req.base_image is not None or req.changes:
        if req.base_image is None or not valid_changes(req.changes, room):
            raise ImageGenError("rejected", prompts.refusal)
        targets = {**SURFACE_VI, "lighting": "Ánh sáng", "other_room_part": "Chi tiết phòng"}
        actions = {"remove": "Bỏ", "keep": "Giữ", "add_back": "Khôi phục"}
        changes = [
            f"{actions[c.action]}: {c.object}" if c.target == "furniture" else f"{targets[c.target]}: {c.value}"
            for c in req.changes
        ]
        return prompts.edit_prompt.format(surfaces="", furniture="", changes="\n".join(changes)).strip()

    if not req.surfaces:
        raise ImageGenError("rejected", "Vui lòng chọn bề mặt cần thay vật liệu.")
    materials = []
    sample = 1
    for item in req.surfaces:
        if not room_edit_allowed(item.material_name) or (item.description and not room_edit_allowed(item.description)):
            raise ImageGenError("rejected", "Tên hoặc mô tả vật liệu không hợp lệ.")
        label = f"{SURFACE_VI[item.surface]}: {item.material_name} {item.description}".strip()
        if with_swatches and item.swatch:
            sample += 1
            label += f" (mẫu ở ảnh {sample})"
        materials.append(label)
    if req.furniture.mode == "keep_some" and not keep:
        raise ImageGenError("rejected", "Vui lòng chọn nội thất cần giữ.")
    rule = prompts.manifest["furniture_rules"][req.furniture.mode]
    furniture = rule.format(keep=", ".join(keep))
    return prompts.edit_prompt.format(surfaces="\n".join(materials), furniture=furniture, changes="").strip()


def _upload(image: ImageData, name: str) -> tuple[str, bytes, str]:
    """C5 [2]: giải mã trước khi gửi multipart, dùng tên file do assistant đặt."""
    try:
        data = image.decoded()
    except ValueError as exc:
        raise ImageGenError("rejected", "Dữ liệu ảnh không hợp lệ. Vui lòng chọn lại ảnh.") from exc
    return f"{name}.{image.mime.split('/')[1]}", data, image.mime


class OpenAIImageEditGenerator(ImageGenerator):
    """C5 [2]: gọi trực tiếp nguồn ảnh đã chọn, không dùng chuỗi dự phòng của chat."""

    def __init__(self, base_url: str, api_key: str, model: str, *, name: str = "cockpit",
                 timeout_s: float = 180, prompts: RoomPrompts | None = None):
        self.name = name
        self.url = f"{base_url.rstrip('/')}/images/edits"
        self.api_key = api_key
        self.model = model
        self.timeout_s = timeout_s
        self.prompts = prompts or room_prompts(Path(get_settings().prompts_dir))

    def generate(self, req: ImageRequest) -> ImageResponse:
        """C5 [3b]: chỉnh tiếp trên ảnh gần nhất, không áp lại vật liệu lần đầu."""
        source = req.base_image or req.room_photo
        if source is None:
            raise ImageGenError("rejected", "Vui lòng chọn ảnh phòng để tạo ảnh minh hoạ.")
        prompt = build_prompt(req, self.prompts, with_swatches=self.name != "bridge")
        if not self.api_key.strip():
            raise ImageGenError("unavailable", "Chưa cấu hình khoá cho dịch vụ tạo ảnh.")

        # ImageEdit.parse_request của bridge dùng tên trường đơn cho ảnh phòng.
        field = "image" if self.name == "bridge" else "image[]"
        files = [(field, _upload(source, "room"))]
        # Bridge (bật tay) chỉ nhận 1 ảnh: bỏ ảnh mẫu, câu lệnh vẫn có tên + mô tả vật liệu.
        samples = req.surfaces if self.name != "bridge" and not req.changes else []
        for index, surface in enumerate(samples, 1):
            if surface.swatch:
                files.append(("image[]", _upload(surface.swatch, f"swatch-{index}")))
        fields = {"model": self.model, "prompt": prompt, "size": "auto", "n": "1"}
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
            prompt_version=self.prompts.version,
            caption=("Ảnh có chỉnh theo yêu cầu, có thể khác danh sách vật liệu." if req.changes
                     else "Ảnh AI minh hoạ, màu và vân vật liệu thực tế có thể khác."),
        )


def create_image_generator(kind: str, settings: Settings | None = None) -> ImageGenerator:
    """C5 [2]: chọn chính xác nguồn ảnh theo IMAGE_GENERATOR."""
    if kind == "placeholder":
        return PlaceholderImageGenerator()
    s = settings or get_settings()
    prompts = room_prompts(Path(s.prompts_dir))
    if kind == "cockpit":
        return OpenAIImageEditGenerator(s.cockpit_base_url, s.cockpit_api_key, s.cockpit_image_model,
                                        timeout_s=s.image_timeout_s, prompts=prompts)
    if kind == "bridge":
        return OpenAIImageEditGenerator(s.ai_bridge_base_url, s.internal_key, "gpt-image-2",
                                        name=kind, timeout_s=s.image_timeout_s, prompts=prompts)
    raise ValueError(f"Không có IMAGE_GENERATOR '{kind}'")
