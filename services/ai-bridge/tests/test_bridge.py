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
        def create(scenario="normal", key="test-local", timeout=8, idle=600, concurrency=1, on_body=None):
            settings = Settings(_env_file=None, internal_key=key, codex_bin=f"fake-{scenario}",
                                ai_bridge_model="test-model", ai_bridge_timeout_s=timeout,
                                ai_bridge_idle_s=idle, ai_bridge_concurrency=concurrency)
            app = create_app(settings)

            async def observe(scope, receive, send):
                """C5 [3]: xem từng mảnh ASGI trước khi TestClient gom cả phản hồi."""
                async def forward(event):
                    await send(event)
                    if on_body and event["type"] == "http.response.body":
                        on_body(event["body"])

                await app(scope, receive, forward)

            return stack.enter_context(TestClient(observe, headers={"X-Internal-Key": "test-local"}))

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
    {"model": "gpt-image-2"}, {"messages": []}, {"stream_options": {"include_usage": True}},
    {"tool_choice": "required"},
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


def stream_chunks(client, **options):
    """C5 [3]: đọc theo ranh giới SSE và kiểm tra metadata dùng chung."""
    response = client.post(CHAT, json={**BODY, "stream": True, **options})
    assert response.status_code == 200
    assert response.headers["content-type"].startswith("text/event-stream")
    assert response.headers["x-accel-buffering"] == "no"
    frames = response.text.split("\n\n")
    assert frames[-2:] == ["data: [DONE]", ""]
    assert all(frame.startswith("data: ") for frame in frames[:-2])
    chunks = [json.loads(frame[6:]) for frame in frames[:-2]]
    assert chunks[0]["choices"][0]["delta"] == {"role": "assistant"}
    for chunk in chunks:
        if "error" not in chunk:
            assert chunk["object"] == "chat.completion.chunk" and chunk["model"] == BODY["model"]
            assert chunk["id"] == chunks[0]["id"] and chunk["id"].startswith("chatcmpl-")
            assert chunk["created"] == chunks[0]["created"]
    return chunks


def test_stream_before_completion(bridge, tmp_path):
    """C5 [3]: Codex chỉ gửi tiếp sau khi mảnh đầu đã ra khỏi FastAPI."""
    create, _ = bridge

    def release(body):
        if '"content":"Chào"' in body.decode():
            (tmp_path / "requests.go").touch()

    client = create("stream_text", on_body=release)
    chunks = stream_chunks(client, stream_options={"include_usage": True})
    assert chunks[-1]["choices"] == []
    assert chunks[-1]["usage"] == {"prompt_tokens": 7, "completion_tokens": 4, "total_tokens": 11}
    choices = [chunk["choices"][0] for chunk in chunks[:-1]]
    assert all(chunk["usage"] is None for chunk in chunks[:-1])
    assert [c["delta"]["content"] for c in choices[1:-1]] == ["Chào", " b", "ạn"]
    assert all(c["finish_reason"] is None for c in choices[:-1])
    assert choices[-1] == {"index": 0, "delta": {}, "finish_reason": "stop"}


def test_stream_tool_arguments(bridge):
    """C5 [3]: ghép hai lời gọi khi delta cắt giữa escape và cặp surrogate Unicode."""
    create, _ = bridge
    chunks = stream_chunks(create("stream_tools"), tools=TOOLS, tool_choice="required")
    assert all("usage" not in c for c in chunks)
    assert chunks[-1]["choices"][0]["finish_reason"] == "tool_calls"
    parts = [[], []]
    for chunk in chunks[1:-1]:
        d = chunk["choices"][0]["delta"]
        assert set(d) == {"tool_calls"}
        for part in d["tool_calls"]:
            parts[part["index"]].append(part)
    assert parts[0][0]["id"] != parts[1][0]["id"]
    for i, expected in enumerate([{"q": 'Gạch "mờ"\n60×60'}, {"message": "A\\B 👍"}]):
        first, *rest = parts[i]
        assert first["type"] == "function" and first["id"].startswith("call_")
        assert first["function"]["name"] == TOOLS[i]["function"]["name"]
        assert len(rest) > 1
        assert all("id" not in p and set(p["function"]) == {"arguments"} for p in rest)
        assert json.loads("".join(p["function"]["arguments"] for p in parts[i])) == expected


@pytest.mark.parametrize(("scenario", "options", "expected"), [
    ("normal", {}, "Chào bạn"),
    ("auto", {"tools": TOOLS}, "Chào bạn"),
    ("json", {"response_format": {"type": "json_object"}}, '{"ok":true}'),
])
def test_stream_text_and_completed_only(bridge, scenario, options, expected):
    """C5 [3]: ẩn JSON bao ngoài, lấy được cả câu khi CLI không phát delta."""
    create, _ = bridge
    chunks = stream_chunks(create(scenario), **options)
    assert chunks[-1]["choices"][0]["finish_reason"] == "stop"
    texts = [c["choices"][0]["delta"]["content"] for c in chunks[1:-1]]
    assert "".join(texts) == expected
    if scenario == "auto":
        assert len(texts) > 1


def test_stream_final_tool_only(bridge):
    """C5 [3]: lời gọi đầy đủ vẫn có id và index khi CLI không gửi mảnh nào."""
    create, _ = bridge
    chunks = stream_chunks(create("tool"), tools=TOOLS, tool_choice="required")
    call = chunks[1]["choices"][0]["delta"]["tool_calls"][0]
    assert call["index"] == 0 and call["id"]
    assert json.loads(call["function"]["arguments"]) == {"q": "gạch"}
    assert chunks[-1]["choices"][0]["finish_reason"] == "tool_calls"


@pytest.mark.parametrize(("scenario", "status"), [("rate", 429), ("auth", 503), ("timeout", 504)])
def test_stream_error_before_first_delta(bridge, scenario, status):
    """C5 [3]: giữ mã HTTP và Retry-After nếu chưa bắt đầu SSE."""
    create, _ = bridge
    client = create(scenario, timeout=1.5 if scenario == "timeout" else 8)
    r = client.post(CHAT, json={**BODY, "stream": True})
    assert r.status_code == status and "error" in r.json()
    if status == 429:
        assert r.headers["Retry-After"] == "17"


@pytest.mark.parametrize(("scenario", "code"), [
    ("stream_error", "rate_limit_exceeded"), ("stream_changed", "invalid_response"),
])
def test_stream_error_after_delta(bridge, scenario, code):
    """C5 [3]: sau khi gửi header, báo lỗi trong SSE, không báo hoàn tất thành công."""
    create, _ = bridge
    chunks = stream_chunks(create(scenario), stream_options={"include_usage": True})
    assert chunks[-1]["error"]["code"] == code
    assert "private@example.test" not in str(chunks)
    assert all(c["choices"][0]["finish_reason"] is None for c in chunks[:-1])


def test_stream_disconnect_interrupts_turn(bridge):
    """C5 [3]: mô phỏng http.disconnect khi Codex đang chờ để kiểm tra thu hồi slot."""
    create, requests = bridge
    client = create("stream_disconnect")

    async def disconnect():
        scope = {"type": "http", "method": "POST", "path": CHAT, "query_string": b"",
                 "headers": [(b"content-type", b"application/json"), (b"x-internal-key", b"test-local")]}
        body = json.dumps({**BODY, "stream": True}).encode()
        first = asyncio.Event()

        async def receive():
            nonlocal body
            if body:
                data, body = body, None
                return {"type": "http.request", "body": data}
            await first.wait()
            return {"type": "http.disconnect"}

        async def send(event):
            if b'"content"' in event.get("body", b""):
                first.set()

        async with asyncio.timeout(5):
            await client.app(scope, receive, send)
        assert first.is_set()

    client.portal.call(disconnect)
    wait_for(lambda: requests("turn/interrupt"))
    wait_for(lambda: not client.get("/health").json()["running"])
    assert client.get("/health").json()["queue"] == 0
