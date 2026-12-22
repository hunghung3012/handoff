"""C5 [1]: generate_stream với httpx.MockTransport trả SSE soạn sẵn (không gọi mạng)."""

from __future__ import annotations

import json

import httpx
import pytest

from assistant.llm import openai_compat
from assistant.llm.base import LLMError, Message, StreamEvent, ToolSpec
from assistant.llm.openai_compat import OpenAICompatProvider

KEY = "sk-test-stream"
TOOLS = [ToolSpec("reply", "Trả lời", {"type": "object", "properties": {
    "message": {"type": "string"}, "items": {"type": "array", "items": {"type": "object"}}}})]
SSE = {"content-type": "text/event-stream"}


@pytest.fixture(autouse=True)
def no_sleep(monkeypatch):
    monkeypatch.setattr(openai_compat.time, "sleep", lambda s: None)


def sse(*chunks: dict) -> bytes:
    return ("".join(f"data: {json.dumps(c, ensure_ascii=False)}\n\n" for c in chunks) + "data: [DONE]\n\n").encode()


def c_text(d: str) -> dict:
    return {"choices": [{"delta": {"content": d}, "finish_reason": None}], "usage": None}


def c_think(d: str) -> dict:
    return {"choices": [{"delta": {"reasoning_content": d}, "finish_reason": None}], "usage": None}


def c_tool(idx: int, name: str | None = None, args: str = "", call_id: str | None = None) -> dict:
    fn: dict = {}
    if name:
        fn["name"] = name
    if args:
        fn["arguments"] = args
    tc: dict = {"index": idx, "function": fn}
    if call_id:
        tc["id"] = call_id
    return {"choices": [{"delta": {"tool_calls": [tc]}, "finish_reason": None}], "usage": None}


def c_end(prompt: int = 10, completion: int = 20, reason: str = "tool_calls") -> dict:
    return {"choices": [{"delta": {}, "finish_reason": reason}],
            "usage": {"prompt_tokens": prompt, "completion_tokens": completion, "total_tokens": prompt + completion}}


def make(*responses):
    """responses: bytes (200 SSE) | (status, body). Trả (provider, danh sách body đã gửi)."""
    sent, queue = [], list(responses)

    def handler(req: httpx.Request):
        sent.append(json.loads(req.content))
        r = queue.pop(0)
        if isinstance(r, tuple):
            return httpx.Response(r[0], json=r[1])
        return httpx.Response(200, content=r, headers=SSE)

    p = OpenAICompatProvider(name="gw", api_key=KEY, base_url="https://gw.example/v1/", model="m-1",
                             client=httpx.Client(transport=httpx.MockTransport(handler)))
    return p, sent


def run(p, require_tool=True):
    events: list[StreamEvent] = []
    c = p.generate_stream("SYS", [Message(role="user", text="hỏi")], TOOLS, require_tool=require_tool,
                          on_event=events.append)
    return c, events


def test_body_has_stream_flags():
    p, sent = make(sse(c_tool(0, "reply", '{"message":"ok"}', "c0"), c_end()))
    c, _ = run(p)
    assert (c.provider, c.model) == ("gw", "m-1")
    assert sent[0]["stream"] is True
    assert sent[0]["stream_options"] == {"include_usage": True}
    assert sent[0]["tool_choice"] == "auto"


def test_text_deltas_in_order():
    p, _ = make(sse(c_text("Xin"), c_text(" chào"), c_end(reason="stop")))
    c, events = run(p, require_tool=False)
    assert [(e.kind, e.delta) for e in events] == [("text", "Xin"), ("text", " chào")]
    assert c.text == "Xin chào" and c.tool_calls == []


def test_thinking_deltas_and_raw():
    p, _ = make(sse(c_think("suy"), c_think(" nghĩ"), c_tool(0, "reply", '{"message":"xong"}', "r1"), c_end()))
    c, events = run(p)
    assert [e.delta for e in events if e.kind == "thinking"] == ["suy", " nghĩ"]
    assert c.raw["reasoning_content"] == "suy nghĩ"


def test_tool_args_many_pieces_one_index():
    p, _ = make(sse(c_tool(0, "reply", call_id="c1"), c_tool(0, args='{"messa'), c_tool(0, args='ge": "ok"}'), c_end()))
    c, events = run(p)
    args = [e for e in events if e.kind == "tool_args"]
    assert [e.delta for e in args] == ['{"messa', 'ge": "ok"}']
    assert all(e.tool_index == 0 and e.tool_name == "reply" for e in args)
    assert c.tool_calls[0].args == {"message": "ok"} and c.tool_calls[0].id == "c1"


def test_tool_args_interleaved_indexes():
    p, _ = make(sse(c_tool(1, "reply", call_id="c1"), c_tool(0, "search_materials", call_id="c0"),
                    c_tool(0, args='{"q":"gạch"}'), c_tool(1, args='{"message":"xong"}'), c_end()))
    c, events = run(p)
    assert "".join(e.delta for e in events if e.tool_index == 1) == '{"message":"xong"}'
    assert [(t.name, t.args) for t in c.tool_calls] == [("search_materials", {"q": "gạch"}), ("reply", {"message": "xong"})]


def test_tool_args_one_lump_deepseek_style():
    full = '{"stage":"review","message":"Dùng gạch 60x60","items":[]}'
    p, _ = make(sse(c_think("..."), c_tool(0, "reply", full, "d1"), c_end()))
    c, events = run(p)
    assert [e.delta for e in events if e.kind == "tool_args"] == [full]
    assert c.tool_calls[0].args == json.loads(full)


def test_usage_from_last_chunk():
    p, _ = make(sse(c_tool(0, "reply", '{"message":"ok"}', "u0"), c_end(prompt=5, completion=3)))
    c, _ = run(p)
    assert c.usage["prompt_tokens"] == 5 and c.usage["total_tokens"] == 8


def test_completion_equals_non_stream():
    """Cùng dữ liệu: Completion của stream bằng Completion của generate()."""
    args = '{"message":"Gạch \\"60x60\\"\\nok 👍"}'
    p, _ = make(sse(c_think("nghĩ"), c_tool(0, "reply", call_id="c9"), c_tool(0, args=args[:10]),
                    c_tool(0, args=args[10:]), c_end()))
    got, _ = run(p)
    whole = {"choices": [{"message": {"role": "assistant", "content": None, "reasoning_content": "nghĩ",
                                      "tool_calls": [{"id": "c9", "type": "function",
                                                      "function": {"name": "reply", "arguments": args}}]},
                          "finish_reason": "tool_calls"}],
             "usage": {"prompt_tokens": 10, "completion_tokens": 20, "total_tokens": 30}}
    ref = p._parse(whole)
    assert (got.text, got.tool_calls, got.raw, got.usage) == (ref.text, ref.tool_calls, ref.raw, ref.usage)


def test_bad_tool_json_raises_like_non_stream():
    p, _ = make(sse(c_tool(0, "reply", '{"message":', "x"), c_end()))
    with pytest.raises(LLMError, match="sai JSON") as e:
        run(p)
    assert e.value.retryable


def test_nudge_once_when_text_only():
    p, sent = make(sse(c_text("không gọi công cụ"), c_end(reason="stop")),
                   sse(c_tool(0, "reply", '{"message":"ok"}', "c1"), c_end(prompt=1, completion=1)))
    c, events = run(p)
    assert len(sent) == 2 and sent[1]["stream"] is True
    assert sent[1]["messages"][-1]["content"] == openai_compat.NUDGE
    assert c.tool_calls[0].name == "reply"
    assert c.usage["prompt_tokens"] == 11  # cộng 2 lượt
    assert events[0].kind == "text"


def test_retry_before_first_byte():
    p, sent = make((503, {"error": {"message": "busy"}}), sse(c_tool(0, "reply", '{"message":"ok"}', "c1"), c_end()))
    c, _ = run(p)
    assert len(sent) == 2 and c.tool_calls[0].args == {"message": "ok"}


def test_http_error_hides_key():
    p, _ = make((401, {"error": {"message": f"bad key {KEY}"}}))
    with pytest.raises(LLMError) as e:
        run(p)
    assert KEY not in str(e.value) and "***" in str(e.value) and not e.value.retryable


class _Broken(httpx.SyncByteStream):
    def __iter__(self):
        yield b"data: " + json.dumps(c_text("Xin")).encode() + b"\n\n"
        raise httpx.ReadError("network gone")


def test_mid_stream_disconnect_no_retry():
    calls = []

    def handler(req):
        calls.append(1)
        return httpx.Response(200, stream=_Broken(), headers=SSE)

    p = OpenAICompatProvider(name="gw", api_key=KEY, base_url="https://gw.example/v1/", model="m-1",
                             client=httpx.Client(transport=httpx.MockTransport(handler)))
    with pytest.raises(LLMError) as e:
        run(p)
    assert e.value.retryable and len(calls) == 1
