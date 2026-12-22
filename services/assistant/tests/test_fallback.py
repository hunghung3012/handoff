"""C5 [4]: dự phòng theo lịch sử từng lượt, không gọi CLI hay mạng."""

from unittest.mock import Mock

import pytest

from assistant.llm.base import (
    Completion,
    LLMError,
    LLMProvider,
    Message,
    StreamEvent,
    ToolCall,
    ToolResult,
    ToolSpec,
)
from assistant.llm.fallback import FallbackProvider


@pytest.fixture
def llm():
    primary, secondary = Mock(spec=LLMProvider), Mock(spec=LLMProvider)
    primary.name, primary.model = "codex", "astra"
    secondary.name, secondary.model = "gateway", "deepseek"
    return FallbackProvider(primary, secondary)


def test_fallback_sticks_only_for_current_turn(llm, caplog):
    """C5 [4]: lỗi vĩnh viễn cũng chuyển, vòng sau không thử lại Codex, lượt khác vẫn dùng Codex."""
    llm.primary.generate.side_effect = [LLMError("Codex hết hạn mức ChatGPT"), Completion("Lượt mới", [])]
    search = ToolCall("search", {"q": "gạch"}, "s1")
    llm.secondary.generate.side_effect = [
        Completion(None, [search], raw={"id": "g1"}, usage={"total_tokens": 7}),
        Completion("Đã tra", []),
    ]
    messages = [Message("user", "Tin nhắn riêng"), Message("assistant", raw_provider="codex"),
                Message("tool", tool_results=[])]
    tools = [ToolSpec("search", "Tìm", {})]
    c = llm.generate("Prompt riêng", messages, tools)
    assert (llm.name, llm.model) == ("codex", "astra")
    assert (c.provider, c.model) == ("gateway", "deepseek")
    assert c.raw == {"id": "g1"} and c.usage == {"total_tokens": 7}
    llm.primary.generate.assert_called_once_with("Prompt riêng", messages, tools, require_tool=True)
    llm.secondary.generate.assert_called_once_with("Prompt riêng", messages, tools, require_tool=True)

    history = [*messages, Message("assistant", tool_calls=c.tool_calls, raw=c.raw, raw_provider=c.provider),
               Message("tool", tool_results=[ToolResult(search, {"total": 2})])]
    assert llm.generate("Prompt riêng", history, tools).text == "Đã tra"
    assert llm.primary.generate.call_count == 1 and llm.secondary.generate.call_count == 2
    assert len(caplog.messages) == 1 and "hết hạn mức" in caplog.messages[0]
    assert "Prompt riêng" not in caplog.text and "Tin nhắn riêng" not in caplog.text

    fresh = llm.generate("sys", [Message("user", "Hỏi tiếp")], [])
    assert (fresh.text, fresh.provider, fresh.model) == ("Lượt mới", "codex", "astra")
    assert llm.secondary.generate.call_count == 2


def test_latest_assistant_wins_and_metadata_is_preserved(llm):
    history = [Message("assistant", raw_provider="gateway"), Message("assistant", raw_provider="codex"),
               Message("tool")]
    llm.primary.generate.return_value = Completion("ok", [], provider="codex", model="astra-version")
    c = llm.generate("sys", history, [])
    assert (c.provider, c.model) == ("codex", "astra-version")
    llm.secondary.generate.assert_not_called()


def test_stream_forwards_callback_and_options(llm):
    """C5 [4]: cùng transcript, require_tool và on_event cho cả hai provider."""
    events = []
    emit = events.append
    event = StreamEvent("tool_args", '{"message":"ok"}', tool_name="reply")

    def respond(system, messages, tools, *, require_tool, on_event):
        on_event(event)
        return Completion(None, [ToolCall("reply", {"message": "ok"})])

    llm.primary.generate_stream.side_effect = LLMError("Quá giờ", retryable=True)
    llm.secondary.generate_stream.side_effect = respond
    history = [Message("user", "Hỏi")]
    tools = [ToolSpec("reply", "Trả lời", {})]
    c = llm.generate_stream("sys", history, tools, require_tool=False, on_event=emit)
    for p in (llm.primary, llm.secondary):
        p.generate_stream.assert_called_once_with("sys", history, tools, require_tool=False, on_event=emit)
        p.generate.assert_not_called()
    assert events == [event] and (c.provider, c.model) == ("gateway", "deepseek")


@pytest.mark.parametrize("retryable", [True, False])
def test_both_fail(llm, retryable):
    llm.primary.generate.side_effect = LLMError("Chưa đăng nhập", retryable=not retryable)
    error = LLMError("Cổng quá tải", retryable=retryable)
    llm.secondary.generate.side_effect = error
    with pytest.raises(LLMError, match="Cổng quá tải.*Chưa đăng nhập") as exc:
        llm.generate("sys", [], [])
    assert exc.value.retryable is retryable and exc.value.__cause__ is error


def test_programming_error_does_not_switch_provider(llm):
    llm.primary.generate.side_effect = ValueError("bad input")
    with pytest.raises(ValueError, match="bad input"):
        llm.generate("sys", [], [])
    llm.secondary.generate.assert_not_called()
