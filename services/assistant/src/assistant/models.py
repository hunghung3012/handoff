"""Hợp đồng API của assistant. Không có tiền: giá chỉ đọc từ catalog, hiển thị nguyên văn."""

from __future__ import annotations

from typing import Literal

from pydantic import BaseModel, Field

Stage = Literal["gather", "review", "offer_image", "done"]
Surface = Literal["floor", "wall", "ceiling"]


class DefectCtx(BaseModel):
    label: str = Field(description="nhãn model, vd. Minor_Crack")
    name: str = Field(description="tên tiếng Việt, vd. Nứt nhỏ (nứt chân chim)")
    photos: int = Field(description="số ảnh thấy lỗi này")
    regions: int = Field(description="số vùng khoanh được trên các ảnh")
    max_confidence: float


class RoomConditionCtx(BaseModel):
    """B6: tình trạng khu vực từ ảnh tường, ĐÃ được thợ xác nhận; chỉ các lỗi thợ giữ lại."""

    confirmed_at: str
    photos: int
    defects: list[DefectCtx] = []


class RoomCtx(BaseModel):
    id: str
    name: str
    kind: str | None = None
    floor_m2: str | None = None
    wall_m2: str | None = None
    ceiling_m2: str | None = None
    length_m: str | None = None
    width_m: str | None = None
    height_m: str | None = None
    condition: RoomConditionCtx | None = None


class WorkCtx(BaseModel):
    surface: Surface
    work: str
    name: str
    resources: list[str] = Field(description="resource_id vật liệu của công việc (vật liệu chính đứng đầu)")


class ProjectContext(BaseModel):
    project_name: str
    region: str = "da-nang"
    address: str | None = None
    rooms: list[RoomCtx] = []
    works: list[WorkCtx] = []


class ProposalItem(BaseModel):
    room_id: str
    surface: Surface
    work: str
    resource_id: str
    material_id: str
    reason: str | None = None
    alternatives: list[str] = []
    #: thợ tự sửa trên giao diện (AI phải giữ nguyên)
    edited_by_user: bool = False


class Turn(BaseModel):
    role: Literal["user", "assistant"]
    text: str


class ImageInput(BaseModel):
    """Ảnh người dùng gửi: URL ký (gateway lấy từ Cloudinary) hoặc base64."""

    url: str | None = None
    b64: str | None = None
    mime: str = "image/jpeg"


class ChatRequest(BaseModel):
    context: ProjectContext
    history: list[Turn] = []
    text: str | None = Field(default=None, max_length=4000)
    image: ImageInput | None = None
    event: Literal["proposal_confirmed", "image_declined"] | None = None
    stage: Stage = "gather"
    proposal: list[ProposalItem] = []


class Question(BaseModel):
    """C5 [2]: câu hỏi nhanh gửi thợ; multi=True cho phép chọn nhiều lựa chọn."""

    id: str
    text: str
    options: list[str] = []
    multi: bool = False


class ChatResponse(BaseModel):
    stage: Stage
    message: str
    questions: list[Question] = []
    #: None = không đổi danh sách; [] = xoá hết
    proposal: list[ProposalItem] | None = None
    observations: str | None = None
    #: dòng AI đề xuất nhưng bị loại khi kiểm (mã không có trong catalog, sai tài nguyên…)
    dropped: list[str] = []
    prompt_version: str
    model: str
    tool_calls: int = 0


class ImageRequest(BaseModel):
    context: ProjectContext
    proposal: list[ProposalItem]
    #: tên vật liệu để vẽ lên ảnh minh hoạ (gateway tra từ catalog)
    material_names: dict[str, str] = {}


class ImageResponse(BaseModel):
    image_b64: str
    mime: str = "image/png"
    generator: str
    placeholder: bool
    caption: str
