"""C5 [5]: agent assistant → provider HTTP → FastAPI bridge → CLI JSONL giả."""

import json
import socket
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from unittest.mock import Mock

import pytest
import uvicorn

from ai_bridge.config import Settings
from ai_bridge.main import create_app


@pytest.fixture
def assistant_provider(fake_codex, monkeypatch, scenario):
    """C5 [5]: chạy bridge trên cổng loopback tạm, không cần cài assistant vào môi trường bridge."""
    monkeypatch.syspath_prepend(str(Path(__file__).resolve().parents[2] / "assistant" / "src"))
    from assistant.config import Settings as AssistantSettings
    from assistant.llm.factory import create_provider

    app = create_app(Settings(_env_file=None, internal_key="test-local", codex_bin=f"fake-{scenario}",
                              ai_bridge_model="test-model", ai_bridge_timeout_s=8))
    config = uvicorn.Config(app, host="127.0.0.1", port=0, ws="none", log_config=None, access_log=False)
    server = uvicorn.Server(config)
    with socket.socket() as listener, ThreadPoolExecutor(max_workers=1) as worker:
        listener.bind((config.host, config.port))
        port = listener.getsockname()[1]
        running = worker.submit(server.run, sockets=[listener])
        try:
            deadline = time.monotonic() + 10
            while not server.started:
                if running.done():
                    running.result()
                    pytest.fail("Bridge đã dừng trước khi nhận yêu cầu")
                if time.monotonic() >= deadline:
                    pytest.fail("Bridge không khởi động kịp")
                time.sleep(0.01)

            monkeypatch.setenv("NO_PROXY", "127.0.0.1")
            monkeypatch.setenv("LLM_PROVIDER", "bridge")
            monkeypatch.setenv("LLM_FALLBACK_PROVIDER", "none")
            monkeypatch.setenv("AI_BRIDGE_BASE_URL", f"http://127.0.0.1:{port}/v1")
            monkeypatch.setenv("AI_BRIDGE_MODEL", "test-model")
            settings = AssistantSettings(_env_file=None, llm_timeout_s=10)
            provider = create_provider(settings)
            with provider._client:
                yield provider, settings
        finally:
            server.should_exit = True
            running.result(timeout=10)


@pytest.mark.parametrize("scenario", ["advisor", "importer"])
@pytest.mark.parametrize("stream", [False, True])
def test_assistant_via_bridge(assistant_provider, fake_codex, scenario, stream):
    """C5 [5]: cả hai agent nhận đúng reply, nguồn model và các mảnh SSE qua HTTP thật."""
    from assistant.agent import MaterialAdvisor
    from assistant.catalog import CatalogClient
    from assistant.import_agent import ImportChatRequest, MaterialImporter
    from assistant.models import ChatRequest
    from assistant.prompts import get_library

    provider, settings = assistant_provider

    def work_turns():
        """C6 [2b]: bỏ lượt phân loại phạm vi (lớp 1) khi đếm lượt làm việc của agent."""
        return [t for t in fake_codex("turn/start")
                if "scope_check" not in t["params"]["outputSchema"]["properties"]["calls"]["items"]["properties"]["name"]["enum"]]
    catalog = Mock(spec=CatalogClient)
    catalog.categories.return_value = [{"id": "tile", "name": "Gạch lát nền"}]
    events = []
    emit = events.append if stream else None
    if scenario == "advisor":
        agent = MaterialAdvisor(provider, get_library(settings.prompts_dir), catalog)
        req = ChatRequest(context={"project_name": "Phòng thử"}, text="Tư vấn gạch")
        result = agent.chat(req, emit=emit)
        assert result.message == "Bạn muốn chọn loại gạch nào?" and result.tool_calls == 1
        first, second = work_turns()
        history = [json.loads(part["text"]) for part in second["params"]["input"]]
        call = history[-2]["tool_calls"][0]
        assert call["function"]["name"] == "list_material_categories"
        assert history[-1]["tool_call_id"] == call["id"]
        assert json.loads(history[-1]["content"])["items"][0]["name"] == "Gạch lát nền"
        assert first["params"]["threadId"] != second["params"]["threadId"]
    else:
        agent = MaterialImporter(provider, get_library(settings.import_prompts_dir), catalog)
        req = ImportChatRequest(event="start", document={
            "filename": "bang.csv", "kind": "csv",
            "sheets": [{"name": "BG", "rows": [["Tên", "Đơn vị"], ["Gạch", "m2"]]}],
        })
        result = agent.chat(req, emit=emit)
        assert result.message == "Đã ghép cột" and not result.dropped
        assert result.mappings[0].columns == {"name": 0, "unit": 1}
        assert len(work_turns()) == 1

    assert result.model == "bridge:test-model"
    assert len(fake_codex("initialize")) == 1
    for turn in work_turns():
        calls = turn["params"]["outputSchema"]["properties"]["calls"]
        assert calls["minItems"] == 1
        assert "reply" in calls["items"]["properties"]["name"]["enum"]
    if stream:
        deltas = [e["delta"] for e in events if e["type"] == "text"]
        assert len(deltas) > 1 and "".join(deltas) == result.message
