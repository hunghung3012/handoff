"""C5 [4]: dùng chung CLI giả và truy vết JSONL cho chat và ảnh."""

import asyncio
import json
import sys
from contextlib import ExitStack
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from ai_bridge.config import Settings
from ai_bridge.main import create_app

FAKE = Path(__file__).with_name("fake_codex.py")


@pytest.fixture
def fake_codex(tmp_path, monkeypatch):
    """C5 [5]: dùng cùng CLI giả cho TestClient và server HTTP trên loopback."""
    trace = tmp_path / "requests.jsonl"
    launch = asyncio.create_subprocess_exec
    monkeypatch.setenv("INTERNAL_KEY", "test-local")
    monkeypatch.setenv("CODEX_HOME", str(tmp_path / "codex-home"))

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

    return requests


@pytest.fixture
def bridge(fake_codex):
    """C5 [5]: tạo TestClient với CLI giả và trả hàm đọc các yêu cầu JSONL."""
    with ExitStack() as stack:
        def create(scenario="normal", key="test-local", timeout=8, idle=600, concurrency=1, on_body=None,
                   image_timeout=8):
            settings = Settings(_env_file=None, internal_key=key, codex_bin=f"fake-{scenario}",
                                ai_bridge_model="test-model", ai_bridge_timeout_s=timeout,
                                ai_bridge_image_timeout_s=image_timeout,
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

        yield create, fake_codex
