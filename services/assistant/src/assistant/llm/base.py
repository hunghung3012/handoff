"""Lớp chung cho 'não' LLM. Agent, prompt, công cụ chỉ biết các kiểu ở đây; đổi nhà cung cấp = 1 lớp con mới."""

from __future__ import annotations

from abc import ABC, abstractmethod
from collections.abc import Callable
from dataclasses import dataclass, field
from typing import Any, Literal


@dataclass
class ImagePart:
    data_b64: str
    mime: str = "image/jpeg"


@dataclass
class ToolCall:
    name: str
    args: dict[str, Any]
    id: str = ""


@dataclass
class ToolResult:
    call: ToolCall
    content: dict[str, Any]


@dataclass
class Message:
    role: Literal["user", "assistant", "tool"]
    text: str | None = None
    images: list[ImagePart] = field(default_factory=list)
    tool_calls: list[ToolCall] = field(default_factory=list)
    tool_results: list[ToolResult] = field(default_factory=list)
    #: dữ liệu riêng của nhà cung cấp phải gửi lại nguyên văn ở lượt sau (vd. thoughtSignature của Gemini)
    raw: Any = None
    raw_provider: str | None = None


@dataclass
class ToolSpec:
    name: str
    description: str
    parameters: dict[str, Any]
    # C6 [2b]: chỉ giới hạn lượt phân loại độc lập, không đổi cấu hình provider dùng chung.
    short_output: bool = False
    # C5 [3]: chỉ bật cho công cụ có schema đóng và khai báo đủ required.
    strict: bool = False


SHORT_OUTPUT_TOKENS = 192


def short_request(tools: list[ToolSpec]) -> bool:
    """C6 [2b]: lượt chỉ có một công cụ trả kết quả ngắn."""
    return len(tools) == 1 and tools[0].short_output


@dataclass
class StreamEvent:          # C5 [1]
    kind: Literal["text", "thinking", "tool_args"]
    delta: str
    tool_index: int = 0     # chỉ cho tool_args
    tool_name: str | None = None


@dataclass
class Completion:
    text: str | None
    tool_calls: list[ToolCall]
    raw: Any = None
    usage: dict[str, Any] = field(default_factory=dict)
    provider: str | None = None
    model: str | None = None


class LLMError(RuntimeError):
    """Nhà cung cấp LLM lỗi (mạng, quota, quá tải, trả sai định dạng)."""

    def __init__(self, message: str, retryable: bool = False):
        super().__init__(message)
        self.retryable = retryable


class LLMProvider(ABC):
    name: str
    model: str

    @abstractmethod
    def generate(self, system: str, messages: list[Message], tools: list[ToolSpec], *,
                 require_tool: bool = True) -> Completion:
        """1 lượt sinh. require_tool=True: buộc gọi 1 công cụ (câu trả lời cuối đi qua công cụ `reply`)."""

    def generate_stream(self, system: str, messages: list[Message], tools: list[ToolSpec], *,
                        require_tool: bool = True, on_event: Callable[[StreamEvent], None]) -> Completion:
        """C5 [1]: sinh phát từng mẩu. Mặc định: gọi generate() rồi không phát gì (Gemini / Fake vẫn chạy)."""
        return self.generate(system, messages, tools, require_tool=require_tool)
