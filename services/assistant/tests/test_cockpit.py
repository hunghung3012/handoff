"""C5 [1]: kiểm tra chuỗi provider từ cấu hình tới HTTP, không gọi mạng."""

import json
from functools import partial

import httpx
import pytest

from assistant.config import Settings
from assistant.llm.base import LLMError, Message, ToolSpec
from assistant.llm.factory import create_provider, is_configured
from assistant.llm.fallback import FallbackProvider
from assistant.llm.openai_compat import OpenAICompatProvider

TOOLS = [ToolSpec("reply", "Trả lời", {"type": "object"})]


@pytest.fixture
def settings(monkeypatch):
    """C5 [1]: dùng mặc định của service và khoá giả riêng cho từng cổng."""
    for key in Settings.model_fields:
        monkeypatch.delenv(key.upper(), raising=False)
    return Settings(_env_file=None, llm_provider="cockpit", cockpit_api_key="test-cockpit",
                    internal_key="test-internal", llm_gateway_api_key="test-gateway",
                    llm_gateway_base_url="https://gw.example/v1")


def mock_http(monkeypatch, handler):
    """C5 [1]: giữ nguyên timeout do factory đặt trên mỗi client."""
    transport = httpx.MockTransport(handler)
    monkeypatch.setattr(httpx, "Client", partial(httpx.Client, transport=transport))


@pytest.mark.parametrize(("name", "port", "key", "timeout"), [
    ("cockpit", 63888, "test-cockpit", 60),
    ("bridge", 8004, "test-internal", 120),
])
@pytest.mark.parametrize("stream", [False, True])
def test_primary_tool_choice(monkeypatch, settings, name, port, key, timeout, stream):
    """C5 [1]: cả hai cổng gửi required khi cần và không nhắc nếu model vẫn trả chữ."""
    settings.llm_provider = name
    sent = []

    def handler(request):
        assert str(request.url) == f"http://localhost:{port}/v1/chat/completions"
        assert request.headers["authorization"] == f"Bearer {key}"
        assert request.extensions["timeout"]["read"] == timeout
        body = json.loads(request.content)
        assert body["model"] == "gpt-6.3-astra" and body["stream"] is stream
        sent.append(body.get("tool_choice"))
        if stream:
            return httpx.Response(200, text='data: {"choices":[{"delta":{"content":"ok"}}]}\n\ndata: [DONE]\n\n')
        return httpx.Response(200, json={"choices": [{"message": {"content": "ok"}}]})

    mock_http(monkeypatch, handler)
    provider = create_provider(settings)
    assert isinstance(provider, FallbackProvider)
    assert isinstance(provider.primary, OpenAICompatProvider)
    assert isinstance(provider.secondary, OpenAICompatProvider)
    assert (provider.name, provider.model) == (name, "gpt-6.3-astra")
    assert (provider.secondary.name, provider.secondary.model) == ("gateway", "deepseek-v4.1-flash")
    for tools, required in [(TOOLS, True), (TOOLS, False), ([], True)]:
        if stream:
            c = provider.generate_stream("sys", [], tools, require_tool=required, on_event=lambda e: None)
        else:
            c = provider.generate("sys", [], tools, require_tool=required)
        assert (c.provider, c.model, c.text) == (name, "gpt-6.3-astra", "ok")
    assert sent == ["required", "auto", None]


@pytest.mark.parametrize("failure", [503, "timeout"])
@pytest.mark.parametrize("stream", [False, True])
def test_cockpit_falls_back_to_deepseek(monkeypatch, settings, failure, stream):
    """C5 [1]: chuyển thẳng cùng lịch sử sang DeepSeek và ghi nguồn thực sự trả lời."""
    settings.cockpit_timeout_s = 7
    requests = []

    def handler(request):
        body = json.loads(request.content)
        requests.append(body)
        assert body["stream"] is stream
        if request.url.port == 63888:
            assert request.extensions["timeout"]["read"] == 7
            if failure == "timeout":
                raise httpx.ReadTimeout("timeout", request=request)
            return httpx.Response(503, json={"error": {"message": "busy"}})
        assert str(request.url) == "https://gw.example/v1/chat/completions"
        assert request.headers["authorization"] == "Bearer test-gateway"
        reply = {"tool_calls": [{"id": "r1", "type": "function", "function": {
            "name": "reply", "arguments": '{"message":"DeepSeek"}',
        }}]}
        if stream:
            chunk = json.dumps({"choices": [{"delta": reply}]})
            return httpx.Response(200, text=f"data: {chunk}\n\ndata: [DONE]\n\n")
        return httpx.Response(200, json={"choices": [{"message": reply}]})

    mock_http(monkeypatch, handler)
    provider = create_provider(settings)
    messages = [Message("user", "Tư vấn gạch")]
    if stream:
        events = []
        c = provider.generate_stream("sys", messages, TOOLS, on_event=events.append)
        assert events[0].tool_name == "reply"
    else:
        c = provider.generate("sys", messages, TOOLS)
    assert [(r["model"], r["tool_choice"]) for r in requests] == [
        ("gpt-6.3-astra", "required"), ("deepseek-v4.1-flash", "auto"),
    ]
    assert requests[0]["messages"] == requests[1]["messages"]
    assert (c.provider, c.model) == ("gateway", "deepseek-v4.1-flash")
    assert c.tool_calls[0].args == {"message": "DeepSeek"}


@pytest.mark.parametrize(("name", "key"), [("cockpit", "cockpit_api_key"), ("bridge", "internal_key")])
def test_fallback_settings_and_missing_key(settings, name, key):
    """C5 [1]: đổi model dự phòng, tắt gateway và báo đúng tên khoá bị thiếu."""
    settings.llm_provider = name
    settings.llm_fallback_model = "gpt-6-luna"
    assert create_provider(settings).secondary.model == "gpt-6-luna"
    settings.llm_gateway_api_key = ""
    assert not is_configured(settings)
    settings.llm_fallback_provider = "none"
    assert is_configured(settings)
    assert isinstance(create_provider(settings), OpenAICompatProvider)
    setattr(settings, key, "")
    assert not is_configured(settings)
    with pytest.raises(LLMError, match=key.upper()):
        create_provider(settings)
