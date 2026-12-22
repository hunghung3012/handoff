"""Não giả cho test: trả lần lượt các Completion soạn sẵn, ghi lại những gì được gửi."""

from __future__ import annotations

from collections.abc import Callable

from .base import Completion, LLMProvider, Message, ToolCall, ToolSpec


class FakeProvider(LLMProvider):
    name = "fake"

    def __init__(self, script: list[Completion] | Callable[[str, list[Message]], Completion] | None = None,
                 model: str = "fake-1"):
        self.model = model
        self._script = script if script is not None else []
        self.calls: list[tuple[str, list[Message], list[ToolSpec]]] = []

    def generate(self, system, messages, tools, *, require_tool=True) -> Completion:
        self.calls.append((system, list(messages), tools))
        if callable(self._script):
            return self._script(system, messages)
        if not self._script:
            if len(tools) == 1 and tools[0].name == "scope_check":
                return Completion(None, [ToolCall("scope_check", {"scope": "in", "reason": "(giả)"})])
            return Completion(None, [ToolCall("reply", {"scope": "in", "stage": "gather", "message": "(giả)"})])
        return self._script.pop(0)
