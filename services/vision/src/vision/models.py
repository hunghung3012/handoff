from pydantic import BaseModel, Field, model_validator


class Scale(BaseModel):
    """Thang đo bắt buộc: marker ArUco hoặc 1 cạnh đo thước. Không có thì MoGe lệch +5–7%."""

    marker_mm: float | None = Field(default=None, gt=0, description="Cạnh marker ArUco, mặc định 150")
    known_length_m: float | None = Field(default=None, gt=0, description="1 cạnh phòng đo bằng thước")

    @model_validator(mode="after")
    def need_one(self):
        if self.marker_mm is None and self.known_length_m is None:
            raise ValueError("cần marker_mm hoặc known_length_m")
        return self


class MeasureRequest(BaseModel):
    photos: list[str] = Field(min_length=2, max_length=2, description="2 ảnh vuông góc (URL Storage)")
    scale: Scale


class MeasureResponse(BaseModel):
    length_m: float
    width_m: float
    height_m: float
    error_pct: float
    mode: str
    notes: list[str] = []
