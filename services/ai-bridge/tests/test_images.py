"""C5 [4]: kiểm tra hai endpoint ảnh với app-server JSONL giả."""

import base64
import os
from pathlib import Path

import pytest

from ai_bridge.config import Settings
from ai_bridge.images import ImageOutput
from ai_bridge.openai_types import BridgeError

GENERATE = "/v1/images/generations"
EDIT = "/v1/images/edits"
PROMPT = "Gạch màu xanh"
PNG = b"\x89PNG\r\n\x1a\nfake"
SOURCE = b"\x89PNG\r\n\x1a\nsource"
URL = "data:image/png;base64," + base64.b64encode(SOURCE).decode("ascii")


def assert_image(response, expected=PNG):
    """C5 [4]: đúng một ảnh và không lộ đường dẫn máy chủ."""
    assert response.status_code == 200, response.text
    body = response.json()
    assert set(body) == {"created", "data"} and isinstance(body["created"], int)
    assert body["data"] == [{"b64_json": base64.b64encode(expected).decode("ascii")}]


@pytest.mark.parametrize(("scenario", "expected"), [
    ("image_saved", b"first"), ("image_turn_saved", b"first"), ("image_latest", b"second"),
])
def test_thread_png(bridge, tmp_path, scenario, expected):
    """C5 [4]: savedPath thắng file mới hơn và out.png, thiếu đường dẫn thì dùng PNG mới nhất."""
    create, requests = bridge
    response = create(scenario).post(GENERATE, json={"prompt": PROMPT})
    assert_image(response, b"\x89PNG\r\n\x1a\n" + expected)
    thread = requests("turn/start")[0]["params"]["threadId"]
    folder = tmp_path / "codex-home" / "generated_images" / thread
    assert (folder / "exec-a.png").exists() and (folder / "exec-b.png").exists()
    assert not Path(requests("thread/start")[0]["params"]["cwd"]).exists()


def test_edit_default_codex_home(bridge, monkeypatch, tmp_path):
    """C5 [4]: không đặt CODEX_HOME thì cả CLI lẫn bridge dùng ~/.codex."""
    create, _ = bridge
    monkeypatch.delenv("CODEX_HOME")
    monkeypatch.setenv("USERPROFILE", str(tmp_path))
    monkeypatch.setenv("HOME", str(tmp_path))
    response = create("image_latest").post(EDIT, json={"prompt": PROMPT, "image": URL})
    assert_image(response, b"\x89PNG\r\n\x1a\nsecond")
    assert (tmp_path / ".codex" / "generated_images" / "thread-1" / "exec-b.png").is_file()


@pytest.mark.parametrize(("scenario", "code"), [
    ("image_stale", "missing_image"), ("image_other", "missing_image"),
    ("image_hardlink", "invalid_image_file"), ("image_bad_signature", "invalid_png"),
])
def test_reject_unrelated_or_invalid_png(bridge, tmp_path, scenario, code):
    """C5 [4]: không trả ảnh cũ, ảnh thread khác, liên kết cứng hay file giả đuôi PNG."""
    create, _ = bridge
    if scenario == "image_stale":
        stale = tmp_path / "codex-home" / "generated_images" / "thread-1" / "old.png"
        stale.parent.mkdir(parents=True)
        stale.write_bytes(PNG)
        os.utime(stale, (1, 1))
    response = create(scenario).post(GENERATE, json={"prompt": PROMPT})
    assert response.status_code == 502
    assert response.json()["error"]["code"] == code
    assert "other-thread" not in response.text and str(tmp_path) not in response.text


@pytest.mark.parametrize("thread", ["..", "../other", r"..\other", "/absolute"])
def test_reject_thread_path(tmp_path, thread):
    """C5 [4]: threadId không được đổi nơi đọc ảnh."""
    with pytest.raises(BridgeError, match="thread"):
        ImageOutput(tmp_path / "codex-home", thread, tmp_path)


@pytest.mark.parametrize("scenario", ["image", "image_delayed"])
def test_generation(bridge, scenario):
    """C5 [4]: mỗi lượt ảnh có thư mục riêng, kể cả khi file xuất hiện sau turn/completed."""
    create, requests = bridge
    client = create(scenario, timeout=0.001)
    for _ in range(2):
        assert_image(client.post(GENERATE, json={"model": "gpt-image-2", "prompt": PROMPT, "size": "1024x1024",
                                                 "n": 1}))
        assert not client.get("/health").json()["running"]
    threads = [m["params"] for m in requests("thread/start")]
    turns = [m["params"] for m in requests("turn/start")]
    assert len(threads) == len(turns) == len(requests("initialize")) == 2
    assert threads[0]["cwd"] != threads[1]["cwd"]
    for thread, turn in zip(threads, turns, strict=True):
        assert not Path(thread["cwd"]).exists()
        assert thread["ephemeral"] and thread["sandbox"] == "workspace-write"
        assert turn["model"] == "test-model" and "outputSchema" not in turn
        assert turn["sandboxPolicy"] == {
            "type": "workspaceWrite", "writableRoots": [thread["cwd"]], "networkAccess": False,
            "excludeTmpdirEnvVar": True, "excludeSlashTmp": True,
        }
        assert len(turn["input"]) == 1
        assert all(s in turn["input"][0]["text"] for s in ("$imagegen", PROMPT, "1024x1024", "out.png"))


@pytest.mark.parametrize("multipart", [True, False])
def test_edit(bridge, multipart):
    """C5 [4]: chuyển cùng dữ liệu ảnh, không truyền tên file của client cho Codex."""
    create, requests = bridge
    client = create("image")
    if multipart:
        response = client.post(EDIT, data={"prompt": PROMPT, "n": "1"},
                               files={"image": ("secret-name.png", SOURCE, "image/png")})
    else:
        response = client.post(EDIT, json={"prompt": PROMPT, "image": URL})
    assert_image(response)
    turn, = requests("turn/start")
    text, image = turn["params"]["input"]
    assert "$imagegen" in text["text"] and PROMPT in text["text"] and "out.png" in text["text"]
    assert image == {"type": "image", "url": URL}
    assert "secret-name" not in str(turn)
    assert not Path(requests("thread/start")[0]["params"]["cwd"]).exists()


@pytest.mark.parametrize(("path", "payload"), [
    (GENERATE, {"prompt": "  "}), (GENERATE, {"prompt": PROMPT, "n": 2}),
    (GENERATE, {"prompt": PROMPT, "size": "bad"}), (GENERATE, {"prompt": PROMPT, "model": "test-model"}),
    (EDIT, {"prompt": PROMPT}), (EDIT, {"prompt": PROMPT, "image": "https://example.test/file.png"}),
    (EDIT, {"prompt": PROMPT, "image": "data:image/png;base64,!"}),
    (EDIT, {"prompt": PROMPT, "image": URL, "n": 2}),
])
def test_invalid_json_input(bridge, path, payload):
    """C5 [4]: từ chối yêu cầu sai trước khi tốn lượt."""
    create, requests = bridge
    response = create().post(path, json=payload)
    assert response.status_code == 400 and response.json()["error"]["type"] == "invalid_request_error"
    assert not requests("initialize")


def test_invalid_upload(bridge):
    """C5 [4]: thiếu file, file rỗng, sai MIME hoặc gửi nhiều ảnh."""
    create, requests = bridge
    client = create()
    png = ("image", ("x.png", SOURCE, "image/png"))
    for files in [[("other", png[1])], [("image", ("x.png", b"", "image/png"))],
                  [("image", ("x.txt", b"text", "text/plain"))], [png, png]]:
        response = client.post(EDIT, data={"prompt": PROMPT}, files=files)
        assert response.status_code == 400 and response.json()["error"]["code"] == "invalid_request"
    assert client.post(EDIT, content=b"invalid").status_code == 400
    assert not requests("initialize")


@pytest.mark.parametrize(("scenario", "status", "code"), [
    ("image_missing", 502, "missing_image"), ("image_bad", 502, "invalid_png"),
    ("image_folder", 502, "invalid_image_file"), ("timeout", 504, "timeout"),
    ("rate", 429, "rate_limit_exceeded"), ("blocked", 502, "unexpected_tool"),
])
def test_image_errors_and_cleanup(bridge, scenario, status, code):
    """C5 [4]: luôn dọn thư mục ảnh, kể cả khi timeout hoặc đầu ra lỗi."""
    create, requests = bridge
    client = create(scenario, image_timeout=1.5 if scenario == "timeout" else 8)
    response = client.post(GENERATE, json={"prompt": PROMPT})
    assert response.status_code == status
    error = response.json()["error"]
    assert error["code"] == code
    if scenario.startswith("image_"):
        assert "out.png" in error["message"]
    if scenario == "timeout":
        assert requests("turn/interrupt")
    assert not Path(requests("thread/start")[0]["params"]["cwd"]).exists()
    assert not client.get("/health").json()["running"]


def test_auth_and_timeout_default(bridge, monkeypatch):
    """C5 [4]: xác thực trước khi đọc body, mặc định chờ 240 giây."""
    monkeypatch.delenv("AI_BRIDGE_IMAGE_TIMEOUT_S", raising=False)
    assert Settings(_env_file=None).ai_bridge_image_timeout_s == 240
    create, requests = bridge
    client = create()
    client.headers.pop("X-Internal-Key")
    for path in (GENERATE, EDIT):
        assert client.post(path).status_code == 401
    assert not requests("initialize")


def test_image_chat_isolation(bridge):
    """C5 [4]: không giữ quyền ghi của lượt ảnh trong lượt chat tiếp theo."""
    create, requests = bridge
    client = create("image_in_chat")
    chat = {"model": "test-model", "messages": [{"role": "user", "content": "Xin chào"}]}
    response = client.post("/v1/chat/completions", json=chat)
    assert response.status_code == 502 and response.json()["error"]["code"] == "unexpected_tool"
    client = create("image")
    assert client.post("/v1/chat/completions", json=chat).status_code == 200
    assert_image(client.post(GENERATE, json={"prompt": PROMPT}))
    assert client.post("/v1/chat/completions", json=chat).status_code == 200
    assert [r["params"]["sandbox"] for r in requests("thread/start")][-3:] == [
        "read-only", "workspace-write", "read-only",
    ]
    assert len({r["params"]["cwd"] for r in requests("thread/start")}) == 4
