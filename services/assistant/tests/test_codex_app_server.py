"""C5 [3]: kiểm tra qua pipe thật với CLI Python giả, không gọi Codex."""

import json
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import pytest

from assistant.llm.base import ImagePart, LLMError, Message, ToolCall, ToolResult, ToolSpec
from assistant.llm.codex_app_server import CodexAppServerProvider
from assistant.llm.partial_json import ReplyWatcher

FAKE = Path(__file__).parent / "fakes" / "codex_app_server.py"
TOOLS = [ToolSpec("search", "Tìm mẫu", {"type": "object"}), ToolSpec("reply", "Trả lời", {})]
USER = Message("user", "Gạch", images=[ImagePart("YWJj", "image/png")])


@pytest.fixture
def cli(tmp_path, monkeypatch):
    """C5 [3]: thay đúng lệnh khởi động, giữ nguyên I/O và vòng đời tiến trình."""
    trace = tmp_path / "requests.jsonl"
    popen = subprocess.Popen
    providers = []

    def launch(cmd, **kwargs):
        assert cmd[0].startswith("fake-handoff-") and cmd[1:] == ["app-server"]
        scenario = cmd[0].removeprefix("fake-handoff-")
        return popen([sys.executable, "-X", "utf8", str(FAKE), scenario, str(trace), cmd[1]], **kwargs)

    monkeypatch.setattr(subprocess, "Popen", launch)

    def create(scenario="normal", timeout=5):
        provider = CodexAppServerProvider(bin=f"fake-handoff-{scenario}", model="test-model", effort="medium",
                                           timeout_s=timeout, workdir=tmp_path)
        providers.append(provider)
        return provider

    def requests(method=None):
        messages = [json.loads(line) for line in trace.read_text(encoding="utf-8").splitlines()]
        assert all("jsonrpc" not in m for m in messages)
        return [m for m in messages if method is None or m.get("method") == method]

    yield create, requests
    for p in providers:
        p.close()


def test_protocol_and_image(cli):
    create, requests = cli
    provider = create()
    result = provider.generate("Quy tắc riêng", [USER], TOOLS)
    assert result.raw == {"thread_id": "thread1", "turn_id": "turn1"}
    assert (result.provider, result.model) == ("codex", "test-model")
    assert result.tool_calls == [ToolCall("reply", {"message": 'Chọn "gạch" nhé!', "items": []}, "codex_turn1_0")]
    init, ready, thread, turn = requests()
    assert init["method"] == "initialize" and init["params"]["capabilities"] is None
    assert init["params"]["clientInfo"]["name"] == "handoff_assistant"
    assert ready == {"method": "initialized"}
    p = thread["params"]
    assert p["sandbox"] == "read-only" and p["approvalPolicy"] == "never" and p["ephemeral"] is False
    assert "Quy tắc riêng" in p["developerInstructions"] and "Tìm mẫu" in p["developerInstructions"]
    assert "Không chạy lệnh" in p["developerInstructions"]
    body = turn["params"]
    assert body["effort"] == "medium" and body["model"] == p["model"] == "test-model"
    assert body["sandboxPolicy"] == {"type": "readOnly", "networkAccess": False}
    assert body["approvalPolicy"] == "never"
    assert body["input"] == [
        {"type": "text", "text": "Người dùng: Gạch", "text_elements": []},
        {"type": "image", "url": "data:image/png;base64,YWJj"},
    ]
    schema = body["outputSchema"]
    assert schema["additionalProperties"] is False and schema["required"] == ["calls"]
    calls = schema["properties"]["calls"]
    assert calls["minItems"] == 1 and calls["items"]["additionalProperties"] is False
    assert calls["items"]["properties"]["name"]["enum"] == ["search", "reply"]
    provider.close()
    assert not Path(p["cwd"]).exists()


def test_stream_multiple_calls(cli):
    """C5 [3]: delta tách từng ký tự qua cả escape, khớp ReplyWatcher."""
    create, _ = cli
    events = []
    result = create("stream").generate_stream("sys", [USER], TOOLS, on_event=events.append)
    assert result.tool_calls[0] == ToolCall("search", {"q": "gạch"}, "codex_turn1_0")
    assert len(events) > 1
    assert all((e.kind, e.tool_index, e.tool_name) == ("tool_args", 1, "reply") for e in events)
    assert "".join(e.delta for e in events) == json.dumps(result.tool_calls[1].args, ensure_ascii=False)
    watcher = ReplyWatcher()
    assert "".join(watcher.feed(e.delta).text for e in events) == 'Chọn "gạch" nhé!'


@pytest.mark.parametrize("source", ["codex", "gateway"])
def test_thread_reuse(cli, source):
    """C5 [3]: cùng nguồn chỉ gửi kết quả mới, khác nguồn dựng lại lịch sử."""
    create, requests = cli
    provider = create("reuse")
    c = provider.generate("sys", [USER], TOOLS)
    history = [USER, Message("assistant", tool_calls=c.tool_calls, raw=c.raw, raw_provider=source),
               Message("tool", tool_results=[ToolResult(c.tool_calls[0], {"total": 2})]), Message("user", "Tiếp")]
    provider.generate("sys", history, TOOLS[-1:])
    assert len(requests("initialize")) == 1
    assert len(requests("thread/start")) == (1 if source == "codex" else 2)
    # Mọi turn/start (cả vòng dùng lại thread) gửi effort + model của service, không dựa vào mặc định của
    # ~/.codex/config.toml hay lựa chọn trong app Codex (đo thật 22/12: config high + turn low → 0 token suy nghĩ).
    assert [(t["params"]["effort"], t["params"]["model"]) for t in requests("turn/start")] == [("medium", "test-model")] * 2
    params = requests("turn/start")[-1]["params"]
    assert params["outputSchema"]["properties"]["calls"]["items"]["properties"]["name"]["enum"] == ["reply"]
    inputs = params["input"]
    assert [i["text"] for i in inputs[-2:]] == ['Kết quả công cụ search: {"total": 2}', "Người dùng: Tiếp"]
    if source == "codex":
        assert len(inputs) == 2
    else:
        assert inputs[1]["type"] == "image" and "search" in inputs[2]["text"]


def test_text_only(cli):
    create, requests = cli
    c = create("text").generate("sys", [USER], [], require_tool=False)
    assert c.text == "Chào" and not c.tool_calls
    assert "text" in requests("turn/start")[0]["params"]["outputSchema"]["properties"]


@pytest.mark.parametrize(("scenario", "reason", "retryable"), [
    ("bad_args", "JSON", True), ("unknown", "JSON", True), ("auth", "chưa đăng nhập", False),
    ("error:usageLimitExceeded", "hết hạn mức", False), ("error:modelNotFound", "model test-model", False),
    ("error:serverOverloaded", "không hoàn thành", True), ("interrupted", "gián đoạn", True),
    ("rate_limit", "quá nhiều yêu cầu", True), ("array_args", "JSON", True),
])
def test_failures(cli, scenario, reason, retryable):
    create, _ = cli
    with pytest.raises(LLMError, match=reason) as exc:
        create(scenario).generate("sys", [USER], TOOLS)
    assert exc.value.retryable is retryable
    assert "private@example.test" not in str(exc.value)


@pytest.mark.parametrize("scenario", [
    "block:commandExecution", "block:fileChange", "block:webSearch", "block:mcpToolCall",
    "block:dynamicToolCall", "approval", "timeout",
])
def test_interrupt(cli, scenario):
    """C5 [3]: kiểm tra lệnh ngắt thực sự tới tiến trình con."""
    create, requests = cli
    timeout = scenario == "timeout"
    with pytest.raises(LLMError, match="quá thời gian" if timeout else "đã chặn") as exc:
        create(scenario, timeout=1 if timeout else 5).generate("sys", [USER], TOOLS)
    assert exc.value.retryable is timeout
    assert requests("turn/interrupt")[0]["params"] == {"threadId": "thread1", "turnId": "turn1"}
    if scenario == "approval":
        assert any(m.get("id") == 91 and "error" in m for m in requests())


def test_restart_replays_history(cli):
    """C5 [3]: EOF giữa lượt không để thread cũ lọt sang tiến trình mới."""
    create, requests = cli
    provider = create("crash")
    c = provider.generate("sys", [USER], TOOLS)
    history = [USER, Message("assistant", tool_calls=c.tool_calls, raw=c.raw, raw_provider=c.provider),
               Message("user", "Tiếp")]
    with pytest.raises(LLMError, match="đã dừng") as exc:
        provider.generate("sys", history, TOOLS)
    assert exc.value.retryable
    assert provider.generate("sys", history, TOOLS).tool_calls
    assert len(requests("initialize")) == len(requests("thread/start")) == 2
    assert requests("turn/start")[-1]["params"]["input"][1]["type"] == "image"


def test_concurrent_calls_and_server_retry(cli):
    """C5 [3]: hai yêu cầu dùng một tiến trình, tách thread và chờ server tự thử lại."""
    create, requests = cli
    provider = create("retry")
    with ThreadPoolExecutor(max_workers=2) as pool:
        futures = [pool.submit(provider.generate, "sys", [USER], TOOLS) for _ in range(2)]
        assert {f.result().raw["thread_id"] for f in futures} == {"thread1", "thread2"}
    assert [m["method"] for m in requests()] == [
        "initialize", "initialized", "thread/start", "turn/start", "thread/start", "turn/start",
    ]


def test_missing_binary(tmp_path, monkeypatch):
    """C5 [3]: thiếu CLI chỉ báo lỗi khi gọi và dọn thư mục trống."""
    def missing(*args, **kwargs):
        raise FileNotFoundError

    monkeypatch.setattr(subprocess, "Popen", missing)
    provider = CodexAppServerProvider(bin="missing-handoff-cli", workdir=tmp_path)
    assert not list(tmp_path.iterdir())
    with pytest.raises(LLMError, match="Không tìm thấy Codex"):
        provider.generate("sys", [USER], TOOLS)
    assert not list(tmp_path.iterdir())
