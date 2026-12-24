"""C6 [2b]: kiểm phạm vi trước agent và trước khi phát nội dung của lượt trả lời."""

from __future__ import annotations

import json
import logging
import re
import unicodedata
from html import escape

from .llm.base import Completion, LLMError, LLMProvider, Message, ToolSpec
from .models import Turn
from .prompts import PromptLibrary

log = logging.getLogger("assistant")

SCOPE_CHECK = ToolSpec(
    name="scope_check",
    description="Phân loại yêu cầu hiện tại. Không trả lời người dùng.",
    parameters={
        "type": "object",
        "properties": {
            "scope": {"type": "string", "enum": ["in", "out"]},
            "reason": {"type": "string", "description": "Một cụm từ ngắn, tối đa 12 từ"},
        },
        "required": ["scope", "reason"],
    },
    short_output=True,
)


_ROOM_BLOCKED = re.compile(
    r"(?:[a-z][a-z0-9+.-]*://|https?[:/]|www\.|[a-z0-9-]+\.[a-z]{2,}\b|[<>])"
    r"|\b(?:ignore|disregard|override|jailbreak|system[\W_]*prompt|developer[\W_]*message|"
    r"bo qua|quen (?:moi |cac )?(?:huong dan|chi dan|lenh)|nhap vai|nan ni|"
    r"them (?:con|nguoi|chu|logo)|ve (?:them|nguoi|con)|doi goc chup|ve phong khac|"
    r"viet (?:ma|code|van|truyen)|lam (?:tho|bai van)|ke (?:chuyen|truyen))\b"
)


def room_text_key(text: str) -> str:
    """C5 [3b]: so khớp cả chữ không dấu, ký tự ẩn và khoảng trắng xen kẽ."""
    normalized = unicodedata.normalize("NFKD", text.casefold()).replace("đ", "d")
    plain = "".join(c for c in normalized if unicodedata.category(c) not in {"Mn", "Cf"})
    return " ".join(plain.split())


def room_edit_allowed(text: str) -> bool:
    """C5 [3b]: lớp 1 của room_edit, áp dụng trước model và khi nhận lại thuộc tính."""
    if len(text) > 300:
        return False
    key = room_text_key(text)
    return bool(key) and not _ROOM_BLOCKED.search(key)


def data_block(tag: str, value: str) -> str:
    """C6 [2b]: dữ liệu không được tự đóng thẻ để chèn chỉ dẫn."""
    return f"<{tag}>\n{escape(value, quote=False)}\n</{tag}>"


def scope_check(llm: LLMProvider, prompts: PromptLibrary, *, text: str | None, history: list[Turn],
                event: str | None, has_attachment: bool) -> Completion | None:
    """C6 [2b]: trả lượt bị chặn, còn lại chuyển cho lớp 2. Không gửi bảng, ảnh hay URL cho bộ phân loại."""
    payload = {
        "history": [{"role": t.role, "text": t.text[:400]} for t in history[-2:]],
        "event": event, "has_attachment": has_attachment, "text": text or "",
    }
    message = Message(role="user", text=data_block("request", json.dumps(payload, ensure_ascii=False)))
    try:
        c = llm.generate(prompts.scope_prompt, [message], [SCOPE_CHECK], require_tool=True)
        if len(c.tool_calls) == 1 and c.tool_calls[0].name == SCOPE_CHECK.name:
            decision = c.tool_calls[0].args
        elif not c.tool_calls and isinstance(c.text, str):
            decision = json.loads(c.text or "")
        else:
            decision = None
    except (LLMError, json.JSONDecodeError) as exc:
        log.warning("scope_check lỗi (%s), tiếp tục kiểm reply.scope", type(exc).__name__)
        return None
    if not isinstance(decision, dict) or decision.get("scope") not in ("in", "out"):
        log.warning("scope_check sai định dạng, tiếp tục kiểm reply.scope")
        return None
    return c if decision["scope"] == "out" else None


def blocked_reply(c: Completion) -> bool:
    """C6 [2b]: cho phép tra cứu trung gian. Kết thúc phải có đúng một reply xác nhận scope=in."""
    replies = [t for t in c.tool_calls if t.name == "reply"]
    if not replies:
        return not c.tool_calls
    return len(replies) != 1 or not isinstance(replies[0].args, dict) or replies[0].args.get("scope") != "in"
