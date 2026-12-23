import base64
import io
import shutil
import subprocess
from unittest.mock import Mock

import pytest
from conftest import CTX, InScopeFake
from fastapi.testclient import TestClient
from PIL import Image

from assistant import main
from assistant.config import Settings
from assistant.llm.base import Completion, ToolCall

client = TestClient(main.app)


def test_default_catalog_region():
    """C2 [1.4]: tư vấn và nhập vật liệu cùng mặc định Đà Nẵng."""
    from assistant.catalog import CatalogClient
    from assistant.import_agent import ImportChatRequest
    from assistant.models import ProjectContext

    assert CatalogClient("http://estimator", client=Mock()).region == "da-nang"
    assert ProjectContext(project_name="P").region == "da-nang"
    assert ImportChatRequest().region == "da-nang"


def test_health_reports_provider_and_prompt_version():
    d = client.get("/health").json()
    assert d["service"] == "assistant" and d["prompts"].startswith("material-advisor/")


@pytest.mark.parametrize(("binary", "fallback", "configured"), [
    ("cli", "none", True), (None, "none", False), (None, "gateway", True),
])
def test_health_codex(monkeypatch, binary, fallback, configured):
    """C5 [5]: health chỉ tra đường dẫn, không gọi Codex hay để lộ key và URL."""
    s = Settings(_env_file=None, llm_provider="codex", llm_model="ignored", codex_bin="custom-cli",
                 codex_model="astra", codex_reasoning_effort="medium", llm_fallback_provider=fallback,
                 llm_fallback_model="gpt-6-luna", llm_gateway_api_key="private-key",
                 llm_gateway_base_url="https://private.invalid")
    monkeypatch.setattr(main, "get_settings", lambda: s)
    which = Mock(return_value=binary)
    monkeypatch.setattr(shutil, "which", which)
    monkeypatch.setattr(main, "create_provider", Mock(side_effect=AssertionError("Khởi tạo provider")))
    monkeypatch.setattr(subprocess, "Popen", Mock(side_effect=AssertionError("Chạy CLI")))
    response = client.get("/health")
    which.assert_called_once_with("custom-cli")
    d = response.json()
    assert d["configured"] is configured and d["provider"] == "codex" and d["model"] == "astra"
    assert d["codex"] == {"found": binary is not None, "model": "astra", "effort": "medium"}
    assert d["fallback"] == ({"provider": "gateway", "model": "gpt-6-luna"} if fallback == "gateway" else None)
    assert "private-key" not in response.text and "private.invalid" not in response.text


def test_health_gateway_does_not_probe_codex(monkeypatch):
    """C5 [5]: chế độ gateway giữ LLM_MODEL và bỏ qua cấu hình Codex."""
    s = Settings(_env_file=None, llm_provider="gateway", llm_model="gpt-6-luna", llm_fallback_provider="gateway")
    monkeypatch.setattr(main, "get_settings", lambda: s)
    monkeypatch.setattr(shutil, "which", Mock(side_effect=AssertionError("Tìm Codex")))
    d = client.get("/health").json()
    assert d["model"] == "gpt-6-luna" and d["fallback"] is None and "codex" not in d


def test_chat_uses_configured_provider(monkeypatch, catalog):
    monkeypatch.setattr(main, "_provider", InScopeFake([Completion(None, [ToolCall("reply", {"scope": "in", "stage": "gather", "message": "Chào anh"})])]))
    monkeypatch.setattr(main, "CatalogClient", lambda *a, **k: catalog)
    r = client.post("/chat", json={"context": CTX, "text": "hi"})
    assert r.status_code == 200 and r.json()["message"] == "Chào anh"


def test_llm_failure_is_503_with_reason(monkeypatch, catalog):
    from assistant.llm.base import LLMError

    def boom(*_a):
        raise LLMError("Gemini trả 503: quá tải", retryable=True)

    monkeypatch.setattr(main, "_provider", InScopeFake(boom))
    monkeypatch.setattr(main, "CatalogClient", lambda *a, **k: catalog)
    r = client.post("/chat", json={"context": CTX, "text": "hi"})
    assert r.status_code == 503 and "quá tải" in r.json()["detail"]


def test_placeholder_image_lists_materials():
    body = {"context": CTX, "material_names": {"gach-lat-nen:a": "Gạch vân đá"},
            "proposal": [{"room_id": "r1", "surface": "floor", "work": "tile", "resource_id": "tile_floor", "material_id": "gach-lat-nen:a"}]}
    r = client.post("/images/generate", json=body)
    assert r.status_code == 200
    d = r.json()
    assert d["placeholder"] is True and d["generator"] == "placeholder"
    img = Image.open(io.BytesIO(base64.b64decode(d["image_b64"])))
    assert img.size == (1024, 768)
    assert client.post("/images/generate", json={**body, "proposal": []}).status_code == 422
