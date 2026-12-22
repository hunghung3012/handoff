"""C5 [4]: chuyển nhà cung cấp trong một lượt chat khi nhà cung cấp chính lỗi."""

import logging
from collections.abc import Callable
from dataclasses import replace

from .base import Completion, LLMError, LLMProvider, Message, StreamEvent, ToolSpec

log = logging.getLogger(__name__)


class FallbackProvider(LLMProvider):
    """C5 [4]: chọn theo lịch sử của từng lượt, không lưu trạng thái chuyển trên provider dùng chung."""

    def __init__(self, primary: LLMProvider, secondary: LLMProvider):
        self.primary, self.secondary = primary, secondary
        self.name, self.model = primary.name, primary.model

    def generate(self, system: str, messages: list[Message], tools: list[ToolSpec], *,
                 require_tool: bool = True) -> Completion:
        return self._run(system, messages, tools, require_tool, None)

    def generate_stream(self, system: str, messages: list[Message], tools: list[ToolSpec], *,
                        require_tool: bool = True, on_event: Callable[[StreamEvent], None]) -> Completion:
        """C5 [4]: giữ nguyên callback khi chuyển sang nhà cung cấp dự phòng."""
        return self._run(system, messages, tools, require_tool, on_event)

    def _run(self, system: str, messages: list[Message], tools: list[ToolSpec], require_tool: bool,
             on_event: Callable[[StreamEvent], None] | None) -> Completion:
        """C5 [4]: sau khi chuyển, các vòng công cụ còn lại đi thẳng tới secondary."""
        def call(provider: LLMProvider) -> Completion:
            if on_event is None:
                c = provider.generate(system, messages, tools, require_tool=require_tool)
            else:
                c = provider.generate_stream(system, messages, tools, require_tool=require_tool, on_event=on_event)
            return replace(c, provider=c.provider or provider.name, model=c.model or provider.model)

        last = next((m for m in reversed(messages) if m.role == "assistant"), None)
        if last and last.raw_provider == self.secondary.name:
            return call(self.secondary)

        try:
            return call(self.primary)
        except LLMError as primary_error:
            # Codex chỉ trả lý do đã lọc. Không ghi prompt, lịch sử hay tham số công cụ.
            reason = " ".join(str(primary_error).splitlines())
            log.warning("Chuyển từ %s sang %s do %s", self.primary.name, self.secondary.name, reason)
            try:
                return call(self.secondary)
            except LLMError as secondary_error:
                raise LLMError(
                    f"{self.secondary.name}: {secondary_error} ({self.primary.name}: {reason})",
                    retryable=secondary_error.retryable,
                ) from secondary_error
