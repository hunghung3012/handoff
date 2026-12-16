import base64
import io

from conftest import CTX
from fastapi.testclient import TestClient
from PIL import Image

from assistant import main
from assistant.llm.base import Completion, ToolCall
from assistant.llm.fake import FakeProvider

client = TestClient(main.app)


def test_health_reports_provider_and_prompt_version():
    d = client.get("/health").json()
    assert d["service"] == "assistant" and d["prompts"].startswith("material-advisor/")


def test_chat_uses_configured_provider(monkeypatch, catalog):
    monkeypatch.setattr(main, "_provider", FakeProvider([Completion(None, [ToolCall("reply", {"stage": "gather", "message": "Chào anh"})])]))
    monkeypatch.setattr(main, "CatalogClient", lambda *a, **k: catalog)
    r = client.post("/chat", json={"context": CTX, "text": "hi"})
    assert r.status_code == 200 and r.json()["message"] == "Chào anh"


def test_llm_failure_is_503_with_reason(monkeypatch, catalog):
    from assistant.llm.base import LLMError

    def boom(*_a):
        raise LLMError("Gemini trả 503: quá tải", retryable=True)

    monkeypatch.setattr(main, "_provider", FakeProvider(boom))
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
