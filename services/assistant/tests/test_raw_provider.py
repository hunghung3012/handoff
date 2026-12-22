"""C5 [2]: chuyển lịch sử giữa các nhà cung cấp."""

import httpx
import pytest

from assistant.llm.base import Message, ToolCall
from assistant.llm.gemini import GeminiProvider
from assistant.llm.openai_compat import OpenAICompatProvider


@pytest.mark.parametrize("source", [None, "gateway", "gemini"])
def test_raw_provider(source):
    """C5 [2]: giữ raw cùng nguồn hoặc chưa gắn tên, dựng lại khi đổi nguồn."""
    raw = {"private": "original"}
    message = Message(role="assistant", text="Tra cứu", raw=raw, raw_provider=source,
                      tool_calls=[ToolCall(name="search", args={"q": "a"}, id="1")])
    with httpx.Client() as client:
        options = {"api_key": "k", "base_url": "https://example.test", "model": "test", "client": client}
        gateway = OpenAICompatProvider(name="gateway", **options)
        gemini = GeminiProvider(**options)
        assert gateway._messages("system", [message])[1:] == [raw if source != "gemini" else {
            "role": "assistant", "content": "Tra cứu",
            "tool_calls": [{"id": "1", "type": "function",
                            "function": {"name": "search", "arguments": '{"q": "a"}'}}],
        }]
        assert gemini._contents([message]) == [raw if source != "gateway" else {
            "role": "model", "parts": [{"text": "Tra cứu"}, {"functionCall": {
                "name": "search", "args": {"q": "a"},
            }}],
        }]
