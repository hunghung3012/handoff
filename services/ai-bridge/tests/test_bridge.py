"""C5 [2]: gọi FastAPI và kiểm tra pipe tới CLI Python giả."""

import asyncio
import json
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from contextlib import ExitStack
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from ai_bridge.config import Settings
from ai_bridge.main import create_app

FAKE = Path(__file__).with_name("fake_codex.py")
CHAT = "/v1/chat/completions"
BODY = {"model": "test-model", "messages": [{"role": "user", "content": "Xin chào"}]}
TOOLS = [{"type": "function", "function": {
    "name": name, "description": "Tìm mẫu", "parameters": {"type": "object"},
}} for name in ("search", "reply")]


@pytest.fixture
def bridge(tmp_path, monkeypatch):
    """C5 [2]: thay đúng lệnh mở tiến trình, giữ nguyên pipe và cơ chế timeout."""
    trace = tmp_path / "requests.jsonl"
    launch = asyncio.create_subprocess_exec
    monkeypatch.setenv("INTERNAL_KEY", "test-local")

    async def fake(binary, command, **kwargs):
        assert binary.startswith("fake-") and command == "app-server"
        if binary == "fake-missing":
            raise FileNotFoundError
        return await launch(sys.executable, "-X", "utf8", str(FAKE), binary[5:], str(trace), command, **kwargs)

    monkeypatch.setattr(asyncio, "create_subprocess_exec", fake)

    def requests(method):
        if not trace.exists():
            return []
        items = [json.loads(line) for line in trace.read_text(encoding="utf-8").splitlines()]
        return [item for item in items if item.get("method") == method]

    with ExitStack() as stack:
        def create(scenario="normal", key="test-local", timeout=8, idle=600, concurrency=1):
            settings = Settings(_env_file=None, internal_key=key, codex_bin=f"fake-{scenario}",
                                ai_bridge_model="test-model", ai_bridge_timeout_s=timeout,
                                ai_bridge_idle_s=idle, ai_bridge_concurrency=concurrency)
            return stack.enter_context(TestClient(create_app(settings), headers={"X-Internal-Key": "test-local"}))

        yield create, requests


def test_auth_and_lazy_start(bridge):
    """C5 [2]: cả ba endpoint cần khoá và metadata không làm CLI khởi động."""
    create, requests = bridge
    client = create()
    client.headers.pop("X-Internal-Key")
    for method, path in (("GET", "/health"), ("GET", "/v1/models"), ("POST", CHAT)):
        for headers in ({}, {"Authorization": "Bearer wrong"}, {"X-Internal-Key": "wrong"}):
            r = client.request(method, path, headers=headers)
            assert r.status_code == 401 and r.json()["error"]["type"] == "authentication_error"
    assert create(key="").get("/health").status_code == 401
    client.headers["Authorization"] = "Bearer test-local"
    assert client.get("/health").json() == {"status": "ok", "running": False, "queue": 0}
    models = client.get("/v1/models").json()
    assert models["object"] == "list"
    assert [m["id"] for m in models["data"]] == ["test-model", "gpt-image-2"]
    assert not requests("initialize")


@pytest.mark.parametrize(("scenario", "text"), [("normal", "Chào bạn"), ("early", "Sớm")])
def test_chat_history_images_and_usage(bridge, scenario, text):
    """C5 [2]: lịch sử, kết quả hàm và ảnh chuyển đúng thứ tự sang thread riêng."""
    create, requests = bridge
    client = create(scenario)
    urls = ["data:image/png;base64,YWJj", "https://example.test/photo.png", "http://example.test/p"]
    call = {"type": "function", "id": "c1", "function": {"name": "search", "arguments": "{}"}}
    messages = [
        {"role": "system", "content": "Quy tắc riêng"},
        {"role": "user", "content": [{"type": "text", "text": "Xem ảnh"}] + [
            {"type": "image_url", "image_url": {"url": url}} for url in urls]},
        {"role": "assistant", "content": None, "tool_calls": [call]},
        {"role": "tool", "tool_call_id": "c1", "content": "gạch"},
    ]
    response = client.post(CHAT, json={**BODY, "messages": messages, "reasoning_effort": "medium",
                                       "tool_choice": "none", "tools": TOOLS, "response_format": {"type": "text"}})
    assert response.status_code == 200
    data = response.json()
    assert data["model"] == "test-model" and data["object"] == "chat.completion"
    assert data["choices"] == [{"index": 0, "message": {"role": "assistant", "content": text},
                                "finish_reason": "stop"}]
    assert data["usage"] == {"prompt_tokens": 7, "completion_tokens": 4, "total_tokens": 11}
    thread = requests("thread/start")[0]["params"]
    assert thread["sandbox"] == "read-only" and thread["approvalPolicy"] == "never"
    assert "Quy tắc riêng" in thread["developerInstructions"]
    assert "Tìm mẫu" not in thread["developerInstructions"]
    turn = requests("turn/start")[0]["params"]
    assert turn["model"] == "test-model" and turn["effort"] == "medium" and "outputSchema" not in turn
    assert turn["sandboxPolicy"] == {"type": "readOnly", "networkAccess": False}
    assert len(turn["input"]) == 6
    assert turn["input"][1:4] == [{"type": "image", "url": url} for url in urls]
    assert json.loads(turn["input"][-2]["text"])["tool_calls"] == [call]
    assert json.loads(turn["input"][-1]["text"]) == messages[-1]
    assert client.get("/health").json()["running"]
    assert client.post(CHAT, json=BODY).status_code == 200
    assert len(requests("initialize")) == 1
    assert len(requests("thread/start")) == len(requests("thread/unsubscribe")) == 2


@pytest.mark.parametrize(("choice", "names"), [
    ("required", ["search", "reply"]), ("reply", ["reply"]),
    ({"type": "function", "function": {"name": "reply"}}, ["reply"]),
    ("auto", ["search", "reply"]),
])
def test_tool_calls(bridge, choice, names):
    """C5 [2]: kiểm tra giới hạn tên và cấu trúc tool_calls giống OpenAI."""
    create, requests = bridge
    r = create("tool").post(CHAT, json={**BODY, "tools": TOOLS, "tool_choice": choice})
    result = r.json()["choices"][0]
    assert result["finish_reason"] == "tool_calls" and result["message"]["content"] is None
    call = result["message"]["tool_calls"][0]
    assert call["id"].startswith("call_") and call["type"] == "function"
    assert call["function"]["name"] == names[0] and json.loads(call["function"]["arguments"]) == {"q": "gạch"}
    schema = requests("turn/start")[0]["params"]["outputSchema"]
    calls = schema["properties"]["calls"]
    assert calls["minItems"] == int(choice != "auto")
    assert calls["items"]["properties"]["name"]["enum"] == names


def test_auto_text(bridge):
    create, _ = bridge
    r = create("auto").post(CHAT, json={**BODY, "tools": TOOLS})
    assert r.json()["choices"][0]["message"]["content"] == "Chào bạn"


@pytest.mark.parametrize("kind", ["json_schema", "json_object"])
def test_json(bridge, kind):
    """C5 [2]: chuyển nguyên schema strict, trả content là chuỗi JSON."""
    create, requests = bridge
    schema = {"type": "object", "properties": {"ok": {"type": "boolean"}},
              "required": ["ok"], "additionalProperties": False}
    fmt = {"type": kind}
    if kind == "json_schema":
        fmt["json_schema"] = {"name": "test", "strict": True, "schema": schema}
    r = create("json").post(CHAT, json={**BODY, "response_format": fmt})
    assert json.loads(r.json()["choices"][0]["message"]["content"]) == {"ok": True}
    if kind == "json_schema":
        assert requests("turn/start")[0]["params"]["outputSchema"] == schema


def test_auto_json_schema(bridge):
    """C5 [2]: schema của câu trả lời vẫn có hiệu lực khi có thể gọi hàm."""
    create, requests = bridge
    schema = {"type": "object", "properties": {"ok": {"$ref": "#/$defs/flag"}},
              "required": ["ok"], "additionalProperties": False, "$defs": {"flag": {"type": "boolean"}}}
    fmt = {"type": "json_schema", "json_schema": {"name": "test", "strict": True, "schema": schema}}
    r = create("json_auto").post(CHAT, json={**BODY, "tools": TOOLS, "response_format": fmt})
    assert json.loads(r.json()["choices"][0]["message"]["content"]) == {"ok": True}
    output = requests("turn/start")[0]["params"]["outputSchema"]
    assert output["$defs"] == schema["$defs"]
    assert output["properties"]["text"]["anyOf"][0]["properties"] == schema["properties"]


def test_json_object_rejects_array(bridge):
    """C5 [2]: không chuyển mảng JSON thành câu trả lời kiểu object."""
    create, _ = bridge
    r = create("invalid_json").post(CHAT, json={**BODY, "response_format": {"type": "json_object"}})
    assert r.status_code == 502 and r.json()["error"]["code"] == "invalid_response"


@pytest.mark.parametrize("change", [
    {"model": "gpt-image-2"}, {"messages": []}, {"stream": True}, {"tool_choice": "required"},
    {"tools": TOOLS, "tool_choice": "other"}, {"response_format": {"type": "json_schema"}},
    {"messages": [{"role": "tool", "content": "Thiếu id"}]},
    {"messages": [{"role": "user", "content": [{"type": "image_url", "image_url": {"url": "file:///x"}}]}]},
    {"messages": [{"role": "user", "content": [
        {"type": "image_url", "image_url": {"url": "data:image/png;base64,!!!"}},
    ]}]},
])
def test_bad_input(bridge, change):
    create, requests = bridge
    response = create().post(CHAT, json={**BODY, **change})
    assert response.status_code == 400 and response.json()["error"]["type"] == "invalid_request_error"
    assert not requests("initialize")


@pytest.mark.parametrize(("scenario", "status", "code"), [
    ("rate", 429, "rate_limit_exceeded"), ("quota", 429, "rate_limit_exceeded"),
    ("auth", 503, "codex_not_logged_in"), ("timeout", 504, "timeout"), ("bad_request", 400, "invalid_request"),
    ("crash", 502, "codex_stopped"), ("blocked", 502, "unexpected_tool"), ("approval", 502, "unexpected_tool"),
    ("bad_args", 502, "invalid_response"), ("unknown", 502, "invalid_response"),
    ("auto", 502, "invalid_response"), ("missing", 503, "codex_unavailable"),
])
def test_codex_error(bridge, scenario, status, code):
    """C5 [2]: lọc thông tin riêng và thu hồi phiên lỗi."""
    create, requests = bridge
    client = create(scenario, timeout=1.5 if scenario == "timeout" else 8)
    response = client.post(CHAT, json={**BODY, "tools": TOOLS, "tool_choice": "required"})
    assert response.status_code == status and response.json()["error"]["code"] == code
    assert set(response.json()["error"]) == {"message", "code", "type"}
    assert "private@example.test" not in response.text
    if scenario == "rate":
        assert response.headers["Retry-After"] == "17"
    if scenario in ("blocked", "approval", "timeout"):
        assert requests("turn/interrupt")[0]["params"] == {"threadId": "thread-1", "turnId": "turn-1"}
    assert not client.get("/health").json()["running"]


def wait_for(predicate):
    """C5 [2]: đợi tín hiệu thay vì giả định thời gian khởi động tiến trình."""
    deadline = time.monotonic() + 5
    while not predicate():
        assert time.monotonic() < deadline
        time.sleep(0.02)


def test_idle_shutdown_and_restart(bridge):
    create, requests = bridge
    client = create(idle=0.15)
    assert client.post(CHAT, json=BODY).status_code == 200
    cwd = Path(requests("thread/start")[0]["params"]["cwd"])
    wait_for(lambda: not client.get("/health").json()["running"] and not cwd.exists())
    assert client.post(CHAT, json=BODY).status_code == 200
    assert len(requests("initialize")) == 2


@pytest.mark.parametrize("concurrency", [1, 2])
def test_concurrency_and_queue(bridge, tmp_path, concurrency):
    """C5 [2]: giữ các slot bận, xác nhận số lượt chờ và tái sử dụng tiến trình."""
    create, requests = bridge
    client = create("wait", concurrency=concurrency)
    with ThreadPoolExecutor(max_workers=3) as workers:
        jobs = [workers.submit(client.post, CHAT, json=BODY) for _ in range(3)]
        try:
            wait_for(lambda: len(requests("turn/start")) == concurrency)
            wait_for(lambda: client.get("/health").json()["queue"] == 3 - concurrency)
        finally:
            (tmp_path / "requests.go").touch()
        assert all(job.result().status_code == 200 for job in jobs)
    assert len({r["pid"] for r in requests("turn/start")}) == concurrency
    assert client.get("/health").json()["queue"] == 0
