"""C5 [4]: OpenAICompatProvider với httpx.MockTransport (không gọi mạng)."""

import json

import httpx
import pytest

from assistant.llm import openai_compat
from assistant.llm.base import ImagePart, LLMError, Message, ToolCall, ToolResult, ToolSpec
from assistant.llm.openai_compat import NUDGE, OpenAICompatProvider

KEY = "sk-test-secret-123"
TOOLS = [ToolSpec("reply", "Trả lời", {"$comment": "bỏ", "type": "object",
                                        "properties": {"message": {"type": "string", "$id": "x"}}})]


def text_msg(content="Xin chào"):
    return {"choices": [{"message": {"role": "assistant", "content": content}, "finish_reason": "stop"}],
            "usage": {"prompt_tokens": 10, "completion_tokens": 5, "total_tokens": 15}}


def tool_msg(name="reply", args='{"message": "ok"}', reasoning=None, call_id="call_1"):
    m = {"role": "assistant", "content": None,
         "tool_calls": [{"id": call_id, "type": "function", "function": {"name": name, "arguments": args}}]}
    if reasoning:
        m["reasoning_content"] = reasoning
    return {"choices": [{"message": m, "finish_reason": "tool_calls"}],
            "usage": {"prompt_tokens": 20, "completion_tokens": 7, "total_tokens": 27}}


def make(responses, **kw):
    """responses: list (dict = 200 JSON, (status, dict) = mã khác). Trả (provider, danh sách body đã gửi)."""
    sent, queue = [], list(responses)

    def handler(req: httpx.Request):
        sent.append(json.loads(req.content))
        assert req.headers["authorization"] == f"Bearer {KEY}"
        assert str(req.url) == "https://gw.example/v1/chat/completions"
        r = queue.pop(0)
        status, body = r if isinstance(r, tuple) else (200, r)
        return httpx.Response(status, json=body)

    p = OpenAICompatProvider(name="gateway", api_key=KEY, base_url="https://gw.example/v1/", model="m-1",
                             reasoning_effort=kw.pop("reasoning_effort", "none"),
                             client=httpx.Client(transport=httpx.MockTransport(handler)), **kw)
    return p, sent


@pytest.fixture(autouse=True)
def no_sleep(monkeypatch):
    monkeypatch.setattr(openai_compat.time, "sleep", lambda s: None)


def test_body_auto_tool_choice_clean_schema():
    p, sent = make([tool_msg()])
    c = p.generate("SYS", [Message(role="user", text="hỏi")], TOOLS, require_tool=True)
    assert (c.provider, c.model) == ("gateway", "m-1")
    b = sent[0]
    assert b["model"] == "m-1" and b["stream"] is False
    assert b["messages"][0] == {"role": "system", "content": "SYS"}
    assert b["messages"][1] == {"role": "user", "content": "hỏi"}
    params = b["tools"][0]["function"]["parameters"]
    assert "$comment" not in params and "$id" not in params["properties"]["message"]
    assert b["tools"][0]["type"] == "function" and b["tools"][0]["function"]["name"] == "reply"
    assert b["tool_choice"] == "auto"
    assert b["reasoning_effort"] == "none" and b["temperature"] == 0.3
    assert c.tool_calls == [ToolCall("reply", {"message": "ok"}, "call_1")]


def test_no_tools_no_tool_choice():
    p, sent = make([text_msg()])
    c = p.generate("SYS", [Message(role="user", text="hỏi")], [], require_tool=True)
    assert "tools" not in sent[0] and "tool_choice" not in sent[0]
    assert c.text == "Xin chào" and len(sent) == 1


def test_require_tool_nudges_once_then_uses_second_tool_call():
    p, sent = make([text_msg("[{\"name\":\"reply\"}]"), tool_msg()])
    c = p.generate("SYS", [Message(role="user", text="hỏi")], TOOLS, require_tool=True)
    assert len(sent) == 2
    tail = sent[1]["messages"][-2:]
    assert tail[0]["role"] == "assistant" and tail[0]["content"] == "[{\"name\":\"reply\"}]"
    assert tail[1] == {"role": "user", "content": NUDGE}
    assert sent[1]["tool_choice"] == "auto"
    assert c.tool_calls[0].name == "reply"
    assert c.usage["total_tokens"] == 15 + 27


def test_require_tool_still_text_returns_text_after_two_requests():
    p, sent = make([text_msg("a"), text_msg("b")])
    c = p.generate("SYS", [Message(role="user", text="hỏi")], TOOLS, require_tool=True)
    assert len(sent) == 2 and c.text == "b" and c.tool_calls == []


def test_require_tool_false_single_request():
    p, sent = make([text_msg("a")])
    c = p.generate("SYS", [Message(role="user", text="hỏi")], TOOLS, require_tool=False)
    assert len(sent) == 1 and c.text == "a"


def test_image_part_as_data_url():
    p, sent = make([tool_msg()])
    p.generate("SYS", [Message(role="user", text="ảnh phòng", images=[ImagePart("QUJD", "image/jpeg")])], TOOLS)
    content = sent[0]["messages"][1]["content"]
    assert content[0] == {"type": "text", "text": "ảnh phòng"}
    assert content[1] == {"type": "image_url", "image_url": {"url": "data:image/jpeg;base64,QUJD"}}


def test_tool_loop_resends_reasoning_content_and_tool_call_id():
    p, sent = make([tool_msg("search_materials", '{"q": "gạch"}', reasoning="nghĩ...", call_id="c9"), tool_msg()],
                   reasoning_effort="high")
    msgs = [Message(role="user", text="hỏi")]
    c1 = p.generate("SYS", msgs, TOOLS)
    msgs += [Message(role="assistant", tool_calls=c1.tool_calls, raw=c1.raw),
             Message(role="tool", tool_results=[ToolResult(c1.tool_calls[0], {"items": ["gạch"]})])]
    p.generate("SYS", msgs, TOOLS)
    m = sent[1]["messages"]
    assert m[2]["reasoning_content"] == "nghĩ..." and m[2]["tool_calls"][0]["id"] == "c9"
    assert m[3] == {"role": "tool", "tool_call_id": "c9", "content": '{"items": ["gạch"]}'}
    assert sent[1]["reasoning_effort"] == "high"


def test_assistant_without_raw_rebuilds_tool_calls():
    p, sent = make([tool_msg()])
    p.generate("SYS", [Message(role="user", text="a"), Message(role="assistant", text="trả lời cũ"),
                       Message(role="assistant", tool_calls=[ToolCall("reply", {"message": "ữ"}, "x1")])], TOOLS)
    m = sent[0]["messages"]
    assert m[2] == {"role": "assistant", "content": "trả lời cũ"}
    assert m[3]["tool_calls"] == [{"id": "x1", "type": "function",
                                   "function": {"name": "reply", "arguments": '{"message": "ữ"}'}}]


@pytest.mark.parametrize("args", ["{không phải json", "[1, 2]"])
def test_bad_arguments_json_is_retryable_error(args):
    p, _ = make([tool_msg(args=args)])
    with pytest.raises(LLMError) as e:
        p.generate("SYS", [Message(role="user", text="hỏi")], TOOLS)
    assert e.value.retryable


def test_no_choices_raises():
    p, _ = make([{"choices": []}])
    with pytest.raises(LLMError, match="không trả nội dung"):
        p.generate("SYS", [Message(role="user", text="hỏi")], TOOLS)


def test_503_then_200_retries_once():
    p, sent = make([(503, {"error": {"message": "busy"}}), tool_msg()])
    c = p.generate("SYS", [Message(role="user", text="hỏi")], TOOLS)
    assert len(sent) == 2 and c.tool_calls


def test_503_three_times_model_unavailable():
    p, sent = make([(503, {"error": {"message": "model_unavailable"}})] * 3)
    with pytest.raises(LLMError, match="đổi LLM_MODEL") as e:
        p.generate("SYS", [Message(role="user", text="hỏi")], TOOLS)
    assert len(sent) == 3 and e.value.retryable


def test_401_hints_key_without_leaking_it():
    p, _ = make([(401, {"error": {"message": f"invalid token {KEY}"}})])
    with pytest.raises(LLMError) as e:
        p.generate("SYS", [Message(role="user", text="hỏi")], TOOLS)
    assert "LLM_GATEWAY_API_KEY" in str(e.value) and KEY not in str(e.value)
    assert not e.value.retryable


def test_network_error_retries_then_fails_without_key():
    calls = []

    def handler(req):
        calls.append(1)
        raise httpx.ConnectError("boom")

    p = OpenAICompatProvider(name="gateway", api_key=KEY, base_url="https://gw.example/v1", model="m",
                             client=httpx.Client(transport=httpx.MockTransport(handler)))
    with pytest.raises(LLMError) as e:
        p.generate("SYS", [Message(role="user", text="hỏi")], TOOLS)
    assert len(calls) == 3 and e.value.retryable and KEY not in str(e.value)


@pytest.mark.parametrize(("key", "url", "var"), [("", "https://x", "LLM_GATEWAY_API_KEY"),
                                                 ("k", "", "LLM_GATEWAY_BASE_URL")])
def test_missing_config_names_variable(key, url, var):
    with pytest.raises(LLMError, match=var):
        OpenAICompatProvider(name="gateway", api_key=key, base_url=url, model="m")
