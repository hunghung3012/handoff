"""C5 [3]: sự kiện tiến trình của agent + endpoint /chat/stream (NDJSON)."""

from __future__ import annotations

import json

from conftest import CTX, InScopeFake
from fastapi.testclient import TestClient

from assistant import main
from assistant.agent import MaterialAdvisor
from assistant.config import get_settings
from assistant.llm.base import Completion, LLMError, StreamEvent, ToolCall
from assistant.models import ChatRequest
from assistant.prompts import get_library
from assistant.stream import TurnEmitter, tool_label

LIB = get_library(get_settings().prompts_dir)
client = TestClient(main.app)
ITEM = {"room_id": "r1", "surface": "floor", "work": "tile", "resource_id": "tile_floor",
        "material_id": "gach-lat-nen:a", "reason": "Vân đá sáng"}


def search_then_reply():
    return [Completion(None, [ToolCall("search_materials", {"resource_id": "tile_floor", "query": "van da"}, id="s1")]),
            Completion(None, [ToolCall("reply", {"scope": "in", "stage": "review", "message": "Đề xuất gạch", "items": [ITEM]}, id="r1")])]


class StreamingFake(InScopeFake):
    """Não giả phát sự kiện như cổng thật: suy nghĩ + tham số reply chia mảnh."""

    def __init__(self, script, pieces=7, thinking="Cần tra gạch."):
        super().__init__(script)
        self.pieces, self.thinking = pieces, thinking

    def generate_stream(self, system, messages, tools, *, require_tool=True, on_event):
        c = self.generate(system, messages, tools, require_tool=require_tool)
        for ch in self.thinking:
            on_event(StreamEvent("thinking", ch))
        for i, t in enumerate(c.tool_calls):
            raw = json.dumps(t.args, ensure_ascii=False)
            step = max(1, len(raw) // self.pieces)
            for k in range(0, len(raw), step):
                on_event(StreamEvent("tool_args", raw[k:k + step], tool_index=i, tool_name=t.name))
        return c


def run(llm, catalog, **req):
    events: list[dict] = []
    r = MaterialAdvisor(llm, LIB, catalog).chat(ChatRequest(context=CTX, **req), events.append)
    return r, events


def test_events_order_with_non_streaming_provider(catalog):
    r, ev = run(InScopeFake(search_then_reply()), catalog, text="Vân đá")
    kinds = [(e["type"], e.get("key"), e.get("state")) for e in ev]
    assert kinds == [
        ("status", "read", "running"),
        ("status", "read", "done"),
        ("status", "tool1:search_materials", "running"),
        ("status", "tool1:search_materials", "done"),
        ("pending", None, None),
    ]
    assert ev[2]["text"] == "Đang tra Gạch lát nền" and ev[3]["detail"] == "2 mẫu"
    assert ev[4] == {"type": "pending", "block": "materials", "text": "Đang lập danh sách vật liệu…"}
    assert r.stage == "review" and r.proposal[0].material_id == "gach-lat-nen:a"


def test_tool_label_uses_only_catalog_names(catalog):
    """C6 [2b]: chỉ hiển thị tên nhóm từ catalog, bỏ chữ tự do trong tham số tra cứu."""
    for args in [{"resource_id": "tile_floor"}, {"category": "gach-lat-nen"}, {"category": "Gạch lát nền"}]:
        assert tool_label(catalog, ToolCall("search_materials", args)) == "Đang tra Gạch lát nền"
    assert tool_label(catalog, ToolCall("search_materials", {"category": "Tự đặt"})) == "Đang tra catalog"


def test_same_result_with_or_without_emit(catalog):
    plain = MaterialAdvisor(InScopeFake(search_then_reply()), LIB, catalog).chat(ChatRequest(context=CTX, text="x"))
    streamed, _ = run(StreamingFake(search_then_reply()), catalog, text="x")
    assert plain == streamed


def test_streaming_provider_text_thinking_pending(catalog):
    script = [Completion(None, [ToolCall("reply", {"scope": "in", "stage": "gather", "message": "Anh chọn phân khúc nào ạ?",
                                                   "questions": [{"id": "q", "text": "Phân khúc", "options": ["A"]}]})])]
    _, ev = run(StreamingFake(script), catalog, text="x")
    assert "".join(e["delta"] for e in ev if e["type"] == "text") == "Anh chọn phân khúc nào ạ?"
    assert "".join(e["delta"] for e in ev if e["type"] == "thinking") == "Cần tra gạch."
    assert [e["block"] for e in ev if e["type"] == "pending"] == ["inquiry"]
    # Bước "Đang đọc yêu cầu" xong ngay khi có sự kiện đầu của model, trước suy nghĩ / chữ.
    assert ev[:2] == [{"type": "status", "key": "read", "text": "Đang đọc yêu cầu", "state": "running"},
                      {"type": "status", "key": "read", "text": "Đang đọc yêu cầu", "state": "done"}]
    assert sum(1 for e in ev if e.get("key") == "read") == 2


def test_image_step(catalog):
    import base64
    png = base64.b64encode(b"\x89PNG" + b"0" * 20).decode()
    _, ev = run(InScopeFake([]), catalog, image={"b64": png, "mime": "image/png"})
    assert [(e.get("key"), e.get("state")) for e in ev[:3]] == [("read", "running"), ("image", "running"), ("image", "done")]


def test_nudge_round_does_not_repeat_text(catalog):
    script = [Completion(None, [ToolCall("reply", {"scope": "in", "stage": "review", "message": "Đã gợi ý"})]),
              Completion(None, [ToolCall("reply", {"scope": "in", "stage": "review", "message": "Đã gợi ý xong", "items": [ITEM]})])]
    _, ev = run(StreamingFake(script), catalog, text="x")
    assert "".join(e["delta"] for e in ev if e["type"] == "text") == "Đã gợi ý xong"
    assert [e["block"] for e in ev if e["type"] == "pending"] == ["materials"]


def test_thinking_is_batched():
    now = [0.0]
    out: list[dict] = []
    em = TurnEmitter(out.append, clock=lambda: now[0])
    for i in range(10):
        now[0] = i * 0.05
        em.on_llm(StreamEvent("thinking", str(i)))
    em.flush()
    deltas = [e["delta"] for e in out]
    assert "".join(deltas) == "0123456789" and deltas == ["0123", "456", "789"]


def test_free_text_is_not_streamed():
    """C5 [3] (sửa): chữ thường của model (kể cả JSON trả lời trong content) không tới app;
    chỉ lời nhắn của reply chạy dần."""
    out: list[dict] = []
    em = TurnEmitter(out.append)
    em.on_llm(StreamEvent("text", '{"stage": "gather", "questions": [{"id": "budget"'))
    em.on_llm(StreamEvent("text", "Để tôi tra."))
    em.new_round()
    em.on_llm(StreamEvent("tool_args", '{"scope":"in","message":"Xong"}', tool_name="reply"))
    assert out == [{"type": "text", "delta": "Xong"}]


def test_wait_for_complete_scope_and_release_once():
    """C6 [2b]: message đến trước scope, mỗi vòng phải xác nhận lại phạm vi."""
    events = []
    em = TurnEmitter(events.append)

    def feed(chunk):
        em.on_llm(StreamEvent("tool_args", chunk, tool_name="reply"))

    feed('{"message":"Gạch","scope":"in')
    assert not events
    feed('"')
    assert events == [{"type": "text", "delta": "Gạch"}]
    feed(',"stage":"gather"}')
    for tail in ['valid"}', 'side"}']:
        em.new_round()
        feed('{"message":"Gạch khác","scope":"in')
        feed(tail)
    assert events == [{"type": "text", "delta": "Gạch"}]


def test_text_only_turn_without_scope_is_refused(catalog):
    """C6 [2b]: không phát chữ khi thiếu reply.scope."""

    class TextOnly(InScopeFake):
        def generate_stream(self, system, messages, tools, *, require_tool=True, on_event):
            on_event(StreamEvent("text", "Chào anh"))
            return Completion("Chào anh", [])

    r, ev = run(TextOnly([]), catalog, text="x")
    assert [e for e in ev if e["type"] == "text"] == []
    assert r.message == LIB.refusal


# ------------------------------------------------------------------ endpoint


def lines(r) -> list[dict]:
    return [json.loads(x) for x in r.text.splitlines() if x]


def test_endpoint_final_equals_chat(monkeypatch, catalog):
    monkeypatch.setattr(main, "CatalogClient", lambda *a, **k: catalog)
    monkeypatch.setattr(main, "_provider", InScopeFake(search_then_reply()))
    plain = client.post("/chat", json={"context": CTX, "text": "hi"}).json()
    monkeypatch.setattr(main, "_provider", StreamingFake(search_then_reply()))
    r = client.post("/chat/stream", json={"context": CTX, "text": "hi"})
    assert r.status_code == 200 and r.headers["content-type"].startswith("application/x-ndjson")
    assert r.headers["x-accel-buffering"] == "no"
    ev = lines(r)
    assert ev[-1] == {"type": "final", "response": plain}
    assert [e["type"] for e in ev].count("final") == 1


def test_endpoint_llm_error_is_one_error_event(monkeypatch, catalog):
    def boom(*_a):
        raise LLMError("cổng trả 503: quá tải", retryable=True)

    monkeypatch.setattr(main, "CatalogClient", lambda *a, **k: catalog)
    monkeypatch.setattr(main, "_provider", InScopeFake(boom))
    ev = lines(client.post("/chat/stream", json={"context": CTX, "text": "hi"}))
    errors = [e for e in ev if e["type"] == "error"]
    assert errors == [ev[-1]] and ev[-1]["status"] == 503 and "quá tải" in ev[-1]["message"]
    assert ev[-1]["message"] == "Trợ lý AI tạm thời không trả lời được: cổng trả 503: quá tải"


def test_endpoint_bad_image_is_422(monkeypatch, catalog):
    monkeypatch.setattr(main, "CatalogClient", lambda *a, **k: catalog)
    monkeypatch.setattr(main, "_provider", InScopeFake([]))
    ev = lines(client.post("/chat/stream", json={"context": CTX, "image": {"mime": "image/png"}}))
    assert ev[-1]["type"] == "error" and ev[-1]["status"] == 422


def test_endpoint_requires_internal_key(monkeypatch):
    monkeypatch.setattr(get_settings(), "internal_key", "k1")
    assert client.post("/chat/stream", json={"context": CTX}).status_code == 401


# ------------------------------------------------------------------ C5 [8]: nhập vật liệu qua AI

IMPORT_DOC = {"filename": "bao-gia.xlsx", "kind": "xlsx", "sheets": [{"name": "BG", "rows": [
    ["STT", "Tên hàng", "ĐVT", "Đơn giá"], ["1", "Gạch vân gỗ 60x60", "m2", "185.000"]]}]}
IMPORT_REPLY = {"scope": "in", "message": "Đã ghép 1 bảng.", "ready": True,
                "mappings": [{"sheet": "BG", "first_row": 2, "columns": {"name": 1, "unit": 2, "unit_price": 3},
                              "category_id": "gach-lat-nen"}]}


def import_script():
    return [Completion(None, [ToolCall("search_materials", {"resource_id": "tile_floor"}, id="s1")]),
            Completion(None, [ToolCall("reply", IMPORT_REPLY, id="r1")])]


def test_import_events_and_same_result(catalog):
    from assistant.import_agent import ImportChatRequest, MaterialImporter

    lib = get_library(get_settings().import_prompts_dir)
    req = ImportChatRequest(document=IMPORT_DOC, event="start")
    plain = MaterialImporter(InScopeFake(import_script()), lib, catalog).chat(req)
    ev: list[dict] = []
    streamed = MaterialImporter(StreamingFake(import_script()), lib, catalog).chat(req, ev.append)
    assert plain == streamed
    assert ev[0] == {"type": "status", "key": "read", "text": "Đang đọc file", "state": "running"}
    assert ev[1] == {"type": "pending", "block": "import_table", "text": "Đang dựng bảng vật liệu…"}
    assert [e["block"] for e in ev if e["type"] == "pending"] == ["import_table"]
    assert any(e.get("text") == "Đang tra Gạch lát nền" and e.get("state") == "done" for e in ev)
    assert "".join(e["delta"] for e in ev if e["type"] == "text") == "Đã ghép 1 bảng."


def test_import_endpoint_final_and_error(monkeypatch, catalog):
    monkeypatch.setattr(main, "CatalogClient", lambda *a, **k: catalog)
    monkeypatch.setattr(main, "_provider", InScopeFake(import_script()))
    plain = client.post("/material-import/chat", json={"document": IMPORT_DOC, "event": "start"}).json()
    monkeypatch.setattr(main, "_provider", StreamingFake(import_script()))
    ev = lines(client.post("/material-import/chat/stream", json={"document": IMPORT_DOC, "event": "start"}))
    assert ev[-1] == {"type": "final", "response": plain}

    def boom(*_a):
        raise LLMError("hết quota", retryable=False)

    monkeypatch.setattr(main, "_provider", InScopeFake(boom))
    ev = lines(client.post("/material-import/chat/stream", json={"document": IMPORT_DOC, "event": "start"}))
    assert ev[-1] == {"type": "error", "status": 503, "message": "Trợ lý AI tạm thời không trả lời được: hết quota"}
