"""C5 [2]: chuyển giữa Chat Completions và một lượt Codex độc lập."""

import base64
import json
import time
from typing import Annotated, Literal, Self
from urllib.parse import urlsplit
from uuid import uuid4

from pydantic import BaseModel, Field, model_validator


class BridgeError(Exception):
    """C5 [2]: chỉ đưa thông báo đã lọc ra ngoài service."""

    def __init__(self, status: int, code: str, message: str, retry_after: int | None = None):
        super().__init__(message)
        self.status, self.code, self.retry_after = status, code, retry_after

    def payload(self) -> dict:
        """C5 [3]: cùng cấu trúc lỗi cho HTTP và SSE đã gửi header."""
        kind = {400: "invalid_request_error", 401: "authentication_error", 429: "rate_limit_error"}
        return {"error": {"message": str(self), "type": kind.get(self.status, "server_error"), "code": self.code}}


Name = Annotated[str, Field(pattern=r"^[a-zA-Z0-9_-]{1,64}$")]


class Function(BaseModel):
    """C5 [2]: tên hàm do client khai báo hoặc chọn."""

    name: Name


class Definition(Function):
    """C5 [2]: mô tả hàm để Codex đề xuất tham số."""

    description: str = ""
    parameters: dict = Field(default_factory=dict)
    strict: bool = False


class Tool(BaseModel):
    """C5 [2]: công cụ do bên gọi thực thi."""

    type: Literal["function"]
    function: Definition


class Choice(BaseModel):
    """C5 [2]: chọn đích danh một công cụ theo định dạng OpenAI."""

    type: Literal["function"]
    function: Function


class Arguments(Function):
    """C5 [2]: tham số trong lịch sử là chuỗi JSON."""

    arguments: str


class ToolCall(BaseModel):
    """C5 [2]: giữ id để nối lời gọi với kết quả."""

    id: str = Field(min_length=1)
    type: Literal["function"]
    function: Arguments


class TextPart(BaseModel):
    """C5 [2]: một đoạn chữ trong nội dung nhiều phần."""

    type: Literal["text"]
    text: str


class ImageURL(BaseModel):
    """C5 [2]: chuyển URL trực tiếp, không đọc file hay tải ảnh trong bridge."""

    url: str

    @model_validator(mode="after")
    def check_url(self) -> Self:
        if self.url.startswith("data:image/"):
            header, _, data = self.url.partition(",")
            if not header.endswith(";base64") or not data:
                raise ValueError("Thiếu dữ liệu ảnh")
            base64.b64decode(data, validate=True)
        else:
            parsed = urlsplit(self.url)
            if parsed.scheme not in ("http", "https") or not parsed.hostname:
                raise ValueError("URL ảnh không hợp lệ")
        return self


class ImagePart(BaseModel):
    """C5 [2]: ảnh đi kèm tin nhắn người dùng."""

    type: Literal["image_url"]
    image_url: ImageURL


class Message(BaseModel):
    """C5 [2]: giữ thứ tự văn bản, ảnh và các vòng gọi công cụ."""

    role: Literal["system", "user", "assistant", "tool"]
    content: str | list[TextPart | ImagePart] | None = None
    tool_calls: list[ToolCall] | None = None
    tool_call_id: str | None = None

    @model_validator(mode="after")
    def check_role(self) -> Self:
        if (self.role == "tool") != bool(self.tool_call_id):
            raise ValueError("Tin kết quả cần tool_call_id")
        if self.tool_calls and self.role != "assistant":
            raise ValueError("Chỉ trợ lý được gửi tool_calls")
        if not self.content and not self.tool_calls:
            raise ValueError("Thiếu nội dung")
        if (self.role != "user" and isinstance(self.content, list)
                and any(isinstance(part, ImagePart) for part in self.content)):
            raise ValueError("Ảnh chỉ thuộc tin người dùng")
        return self


class JsonSchema(BaseModel):
    """C5 [2]: schema gửi cho turn/start."""

    name: Name
    definition: dict = Field(alias="schema", min_length=1)
    strict: bool = False


class ResponseFormat(BaseModel):
    """C5 [2]: định dạng của câu trả lời cuối."""

    type: Literal["text", "json_object", "json_schema"] = "text"
    json_schema: JsonSchema | None = None

    @model_validator(mode="after")
    def check_schema(self) -> Self:
        if (self.type == "json_schema") != (self.json_schema is not None):
            raise ValueError("Thiếu hoặc thừa json_schema")
        return self


class StreamOptions(BaseModel):
    """C5 [3]: yêu cầu thêm thống kê token trước [DONE]."""

    include_usage: bool = False


class ChatRequest(BaseModel):
    """C5 [3]: kiểm tra cùng hợp đồng cho JSON và SSE."""

    model: str
    messages: list[Message] = Field(min_length=1)
    tools: list[Tool] = Field(default_factory=list)
    tool_choice: Choice | str = "auto"
    response_format: ResponseFormat = Field(default_factory=ResponseFormat)
    reasoning_effort: str = Field(default="low", min_length=1)
    stream: bool = False
    stream_options: StreamOptions | None = None

    @property
    def names(self) -> list[str]:
        """C5 [2]: giới hạn enum của outputSchema theo tool_choice."""
        if isinstance(self.tool_choice, Choice):
            return [self.tool_choice.function.name]
        if self.tool_choice == "none":
            return []
        if self.tool_choice in ("auto", "required"):
            return [t.function.name for t in self.tools]
        return [self.tool_choice]

    @model_validator(mode="after")
    def check_tools(self) -> Self:
        if self.stream_options is not None and not self.stream:
            raise ValueError("stream_options cần stream=true")
        declared = {t.function.name for t in self.tools}
        if len(declared) != len(self.tools) or not declared.issuperset(self.names):
            raise ValueError("Tên công cụ trùng hoặc chưa khai báo")
        if self.tool_choice == "required" and not self.tools:
            raise ValueError("Thiếu công cụ bắt buộc")
        if all(m.role == "system" for m in self.messages):
            raise ValueError("Thiếu nội dung lượt chat")
        return self

    def output_schema(self) -> dict | None:
        """C5 [2]: ép schema trực tiếp hoặc dùng calls và text khi có công cụ."""
        spec = self.response_format.json_schema
        if not self.names:
            return spec.definition if spec else None
        auto = self.tool_choice == "auto"
        props = {"calls": {
            "type": "array", "minItems": 0 if auto else 1,
            "items": {
                "type": "object", "additionalProperties": False, "required": ["name", "args_json"],
                "properties": {
                    "name": {"type": "string", "enum": self.names},
                    "args_json": {"type": "string"},
                },
            },
        }}
        schema = {"type": "object", "additionalProperties": False, "properties": props}
        if auto and spec:
            # Giữ đường dẫn #/$defs/... của schema gốc khi đặt câu trả lời vào text.
            answer = spec.definition.copy()
            if "$defs" in answer:
                schema["$defs"] = answer.pop("$defs")
            props["text"] = {"anyOf": [answer, {"type": "null"}]}
        elif auto:
            props["text"] = {"type": ["string", "null"]}
        schema["required"] = list(props)
        return schema

    def prompt(self) -> tuple[str, list[dict]]:
        """C5 [2]: dựng lại đầy đủ lịch sử, giữ cả id và tên của từng lời gọi."""
        instructions, inputs = [], []
        for msg in self.messages:
            if msg.role == "system":
                if isinstance(msg.content, list):
                    instructions.extend(p.text for p in msg.content)
                else:
                    instructions.append(msg.content)
                continue
            if not isinstance(msg.content, list):
                inputs.append(_text(msg.model_dump(exclude_none=True)))
                continue
            for part in msg.content:
                if isinstance(part, ImagePart):
                    inputs.append({"type": "image", "url": part.image_url.url})
                else:
                    record = {"role": msg.role, "content": part.text}
                    if msg.tool_call_id:
                        record["tool_call_id"] = msg.tool_call_id
                    inputs.append(_text(record))
            if msg.tool_calls:
                inputs.append(_text({"role": "assistant", "tool_calls": [c.model_dump() for c in msg.tool_calls]}))
        instructions.append("Không chạy lệnh, đọc hay sửa file, truy cập web hoặc dùng công cụ của Codex.")
        if self.names:
            tools = [t.function.model_dump() for t in self.tools if t.function.name in self.names]
            instructions.append("Chỉ đề xuất gọi hàm qua calls, args_json là chuỗi JSON của object tham số. Công cụ: "
                                + json.dumps(tools, ensure_ascii=False))
            if self.tool_choice == "auto":
                instructions.append("Khi gọi hàm, đặt text là null. Nếu không, trả calls rỗng và câu trả lời trong text.")
            else:
                instructions.append("Bắt buộc đề xuất ít nhất một lời gọi trong calls.")
        if self.response_format.type != "text":
            instructions.append("Câu trả lời cuối phải là JSON hợp lệ, không bọc Markdown.")
            if self.response_format.type == "json_object":
                instructions.append("Trả đúng một JSON object.")
        return "\n".join(instructions), inputs

    def completion(self, text: str, usage: dict) -> dict:
        """C5 [2]: không chuyển lời gọi lạ hay tham số JSON hỏng cho ứng dụng."""
        calls = []
        try:
            if self.names:
                obj = json.loads(text)
                if not isinstance(obj, dict) or not isinstance(obj.get("calls"), list):
                    raise ValueError
                for call in obj["calls"]:
                    name, args = call["name"], call["args_json"]
                    if name not in self.names or not isinstance(json.loads(args), dict):
                        raise ValueError
                    calls.append({"id": "call_" + uuid4().hex, "type": "function",
                                  "function": {"name": name, "arguments": args}})
                if not calls and self.tool_choice != "auto":
                    raise ValueError
                text = obj.get("text") if not calls else None
                if not calls and self.response_format.json_schema and text is not None:
                    text = json.dumps(text, ensure_ascii=False)
            if not calls:
                if not isinstance(text, str) or not text.strip():
                    raise ValueError
                if self.response_format.type != "text":
                    value = json.loads(text)
                    if self.response_format.type == "json_object" and not isinstance(value, dict):
                        raise ValueError
        except (TypeError, ValueError, KeyError, RecursionError):
            raise BridgeError(502, "invalid_response", "Codex trả nội dung không hợp lệ") from None

        message = {"role": "assistant", "content": text}
        if calls:
            message["tool_calls"] = calls
        return {
            "id": "chatcmpl-" + uuid4().hex, "object": "chat.completion", "created": int(time.time()),
            "model": self.model, "choices": [{"index": 0, "message": message,
                                            "finish_reason": "tool_calls" if calls else "stop"}],
            "usage": usage,
        }


def _text(record: dict) -> dict:
    """C5 [2]: tách vai trò và dữ liệu hội thoại khỏi chỉ dẫn hệ thống."""
    return {"type": "text", "text": json.dumps(record, ensure_ascii=False), "text_elements": []}
