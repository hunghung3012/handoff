"""C5 [3, 3b]: đọc phòng và chuẩn hoá yêu cầu trước khi thợ xác nhận."""

import json
import re
from collections.abc import Callable

from pydantic import ValidationError

from .llm.base import ImagePart, LLMError, LLMProvider, Message, ToolSpec
from .models import EditDecision, EditRequest, ImageChange, ImageData, RoomInspection
from .prompts import RoomPrompts
from .scope_guard import data_block, room_edit_allowed, room_text_key


def _ask(llm: LLMProvider, system: str, message: Message, tool: ToolSpec) -> dict:
    """C5 [3]: mỗi lượt chỉ được trả một kết quả đúng công cụ đã yêu cầu."""
    completion = llm.generate(system, [message], [tool], require_tool=True)
    calls = completion.tool_calls
    if len(calls) != 1 or calls[0].name != tool.name or not isinstance(calls[0].args, dict):
        return {}
    return calls[0].args


def inspect_room(llm: LLMProvider, prompts: RoomPrompts, photo: ImageData) -> RoomInspection:
    """C5 [3]: chỉ chuyển ảnh gốc cho provider chat."""
    message = Message(role="user", images=[ImagePart(photo.data_b64, photo.mime)])
    tool = ToolSpec("inspect", "Liệt kê nội thất và bề mặt trong ảnh phòng.", prompts.reply_schema, strict=True)
    result = _ask(llm, prompts.system, message, tool)
    try:
        room = RoomInspection.model_validate(result)
    except ValidationError as exc:
        raise LLMError("Kết quả đọc ảnh phòng không hợp lệ.") from exc
    if any(not safe_label(item) for item in room.furniture):
        raise LLMError("Tên nội thất trong kết quả đọc ảnh không hợp lệ.")
    return room


def safe_label(value: str) -> bool:
    """C5 [3b]: loại lệnh và ký tự tách dòng khỏi các cụm thuộc tính dùng trong mẫu."""
    return (
        room_edit_allowed(value)
        and re.fullmatch(r"[\w ,.'()/#%+×–-]+", value) is not None
        and not re.search(
            r"\b(?:ve(?! sinh)|them|chen|viet|tao|logo|quang cao|nguoi|con meo|con cho|"
            r"phong khac|goc chup|draw|add|insert|write|prompt)\b", room_text_key(value)
        )
    )


def valid_changes(changes: list[ImageChange], room: RoomInspection, text: str | None = None) -> bool:
    """C5 [3b]: kiểm cùng quy tắc khi phân loại và khi gateway gửi lại để vẽ."""
    if not room.is_room or not changes:
        return False
    for change in changes:
        if change.target == "furniture":
            if (change.action not in {"remove", "keep", "add_back"} or change.value is not None
                    or change.object not in room.furniture or not safe_label(change.object)):
                return False
        else:
            if change.action != "change" or change.object is not None:
                return False
            if not change.value or not safe_label(change.value):
                return False
            # Chặn chép nguyên câu dài vào câu lệnh ảnh; câu ngắn ("sáng hơn một chút") trùng giá trị là bình thường
            # và đã qua safe_label (chạy thật 24/12: bị từ chối nhầm).
            key = room_text_key(text or "")
            if len(key) > 30 and key in room_text_key(change.value):
                return False
            if change.target == "other_room_part" and not room_text_key(change.value).startswith("cua "):
                return False
    return True


def classify_edit(provider: Callable[[], LLMProvider], prompts: RoomPrompts, req: EditRequest) -> EditDecision:
    """C5 [3b]: dữ liệu không rõ hoặc chỉ dẫn sai đều bị loại trước khi xác nhận."""
    refused = EditDecision(scope="out", reason="Ngoài phạm vi chỉnh phòng.", changes=[],
                           summary_vi=prompts.refusal)
    if not req.inspect.is_room or not room_edit_allowed(req.text):
        return refused
    payload = {
        "inspect": req.inspect.model_dump(),
        "history": [{"role": turn.role, "text": turn.text[:400]} for turn in req.history[-2:]],
        "text": req.text,
    }
    message = Message(role="user", text=data_block("request", json.dumps(payload, ensure_ascii=False)))
    tool = ToolSpec("edit_request", "Phân loại và chuẩn hoá thay đổi trong phòng.", prompts.edit_schema,
                    strict=True)
    result = _ask(provider(), prompts.edit_request, message, tool)
    try:
        decision = EditDecision.model_validate(result)
    except ValidationError:
        return refused
    if (decision.scope != "in" or not decision.summary_vi.strip()
            or not valid_changes(decision.changes, req.inspect, req.text)):
        return refused
    return decision
