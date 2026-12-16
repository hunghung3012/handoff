from typing import Literal

from pydantic import BaseModel, Field, model_validator


class Scale(BaseModel):
    """Thang đo bắt buộc: marker ArUco hoặc 1 cạnh đo thước. Không có thì MoGe lệch +5–7%."""

    marker_mm: float | None = Field(default=None, gt=0, description="Cạnh ô đen marker ArUco, thường 150")
    known_length_m: float | None = Field(default=None, gt=0, description="1 cạnh phòng đo bằng thước")
    known_side: Literal["dai", "rong", "cao"] = Field(
        default="dai", description="known_length_m là cạnh nào: dai (cạnh dài), rong, cao"
    )

    @model_validator(mode="after")
    def need_one(self):
        if self.marker_mm is None and self.known_length_m is None:
            raise ValueError("cần marker_mm hoặc known_length_m")
        return self


class MeasureRequest(BaseModel):
    photos: list[str] = Field(
        min_length=2,
        max_length=2,
        description="2 ảnh VUÔNG GÓC: URL https (ký, có hạn), data URL base64 hoặc đường dẫn file",
    )
    scale: Scale


class MeasureResponse(BaseModel):
    length_m: float
    width_m: float
    height_m: float
    error_pct: float
    mode: str
    scale_how: str | None = None
    notes: list[str] = []


# ----------------------------------------------------------------------------- C3 retexture
SurfaceName = Literal["floor", "wall", "ceiling"]


class Texture(BaseModel):
    """Mẫu bề mặt (data/textures/textures.json). Không có giá: tiền chỉ tính ở estimator."""

    id: str
    name: str
    surfaces: list[SurfaceName] = Field(min_length=1)
    category_id: str | None = None
    tile_cm: list[float] | None = None
    cover_cm: float = Field(gt=0, description="1 ảnh texture phủ bao nhiêu cm thật")
    image: str = Field(description="đường dẫn ảnh, tương đối với thư mục textures")


class TextureList(BaseModel):
    items: list[Texture]


class SurfaceChoice(BaseModel):
    floor: str | None = None
    wall: str | None = None
    ceiling: str | None = None

    @model_validator(mode="after")
    def need_one(self):
        if not (self.floor or self.wall or self.ceiling):
            raise ValueError("chọn ít nhất 1 bề mặt (floor, wall, ceiling)")
        return self

    def picked(self) -> dict[str, str]:
        return {k: v for k, v in (("floor", self.floor), ("wall", self.wall), ("ceiling", self.ceiling)) if v}


class RetextureRequest(BaseModel):
    photo: str = Field(description="1 ảnh phòng: URL https (ký, có hạn), data URL base64 hoặc đường dẫn file")
    surfaces: SurfaceChoice


class AppliedSurface(BaseModel):
    surface: SurfaceName
    texture_id: str
    coverage_pct: float = Field(description="% diện tích ảnh đã dán (để app/thợ thấy dán được bao nhiêu)")


class RetextureResponse(BaseModel):
    before_jpeg_b64: str = Field(description="ảnh gốc đã xoay theo EXIF, cùng kích thước với ảnh sau")
    after_jpeg_b64: str
    width: int | None = None
    height: int | None = None
    applied: list[AppliedSurface]
    mode: str
    notes: list[str] = []
