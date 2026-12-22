"""Nhập vật liệu qua AI: prompt riêng có version, kiểm ghép cột / ô sửa của AI, gộp trạng thái giữa các lượt."""

import pytest
from fastapi.testclient import TestClient

from assistant import main
from assistant.config import get_settings
from assistant.import_agent import ImportChatRequest, MaterialImporter
from assistant.llm.base import Completion, ToolCall
from assistant.llm.fake import FakeProvider
from assistant.prompts import get_library

LIB = get_library(get_settings().import_prompts_dir)
DOC = {"filename": "bao-gia.xlsx", "kind": "xlsx", "sheets": [{"name": "BG", "rows": [
    ["STT", "Tên hàng", "ĐVT", "Đơn giá"],
    ["1", "Gạch vân gỗ 60x60", "m2", "185.000"],
    ["2", "Gạch chống trơn 30x30", "m2", ""],
    ["3", "Tổng cộng", "", ""],
]}]}


def reply(**args):
    return Completion(text=None, tool_calls=[ToolCall("reply", args)])


@pytest.mark.parametrize("via_reply", [True, False])
def test_import_model_after_nudge(catalog, via_reply):
    """C5 [5]: khi phải nhắc ghép cột, dùng model trả lời sau lời nhắc, kể cả khi stream."""
    first = reply(message="Thiếu cột")
    first.provider, first.model = "codex", "astra"
    final = reply(message="Cần bổ sung") if via_reply else Completion("Cần bổ sung", [])
    final.provider, final.model = "gateway", "deepseek-v4.1-flash"
    llm = FakeProvider([first, final])
    req = ImportChatRequest(document=DOC, event="start")
    r = MaterialImporter(llm, LIB, catalog).chat(req, emit=lambda event: None)
    assert len(llm.calls) == 2 and r.message == "Cần bổ sung"
    assert r.model == "gateway:deepseek-v4.1-flash"


def test_prompt_library_is_versioned_and_separate():
    assert LIB.version == "material-import/1.3.1"
    s = LIB.system_prompt()
    assert "Không bao giờ tự nghĩ ra số tiền" in s and "Checklist kiểm tra tài liệu" in s
    assert "Luôn trả `mappings`" in s
    assert set(LIB.reply_schema["required"]) == {"message", "ready"}


def test_first_turn_maps_columns_and_drops_invalid_parts(catalog):
    llm = FakeProvider([reply(
        message="File có 2 vật liệu gạch.",
        questions=[{"id": "q1", "text": "Dòng 2 chưa có giá?", "options": ["Tôi nhập giá", "Lấy giá Sở XD"]}],
        mappings=[
            {"sheet": "BG", "first_row": 2, "last_row": 3, "columns": {"name": 1, "unit": 2, "unit_price": 3, "color": 9, "spec": 1},
             "category_id": "gach-lat-nen"},
            {"sheet": "Không có", "first_row": 1, "columns": {"name": 0}},
        ],
        patches=[
            {"ref": "BG!R3", "field": "unit_price_vnd", "value": "150000"},  # thiếu nguồn giá → bỏ
            {"ref": "BG!R9", "field": "name", "value": "x"},  # dòng không có
            {"ref": "BG!R2", "field": "brand", "value": "Viglacera"},
        ],
        excluded=["BG!R4", "BG!R99"],
        ready=False,
    )])
    r = MaterialImporter(llm, LIB, catalog).chat(ImportChatRequest(document=DOC, event="start"))
    assert r.model == "fake:fake-1"
    assert r.prompt_version == "material-import/1.3.1" and r.questions[0].options == ["Tôi nhập giá", "Lấy giá Sở XD"]
    assert len(r.mappings) == 1 and r.mappings[0].columns == {"name": 1, "unit": 2, "unit_price": 3}
    assert [(p.ref, p.field) for p in r.patches] == [("BG!R2", "brand")]
    assert r.excluded == ["BG!R4"]
    assert any("Không có bảng" in d for d in r.dropped) and any("không ghi nguồn" in d for d in r.dropped)
    assert any("bỏ ghép thêm 'spec'" in d for d in r.dropped)  # 1 cột chỉ 1 trường
    # AI thấy file theo dòng R<n> và danh sách nhóm; nội dung file đánh dấu là dữ liệu.
    system, msgs, tools = llm.calls[0]
    assert "trợ lý nhập dữ liệu vật liệu" in system
    assert "R2: 1 | Gạch vân gỗ 60x60 | m2 | 185.000" in msgs[-1].text and "gach-lat-nen" in msgs[-1].text
    assert {t.name for t in tools} >= {"search_materials", "reply"}


def test_later_turn_merges_state_user_price_and_catalog_lookup(catalog):
    llm = FakeProvider([
        Completion(None, [ToolCall("search_materials", {"resource_id": "tile_floor", "query": "chong tron"})]),
        reply(message="Đã lấy giá Sở XD.", ready=True, patches=[
            {"ref": "BG!R3", "field": "unit_price_vnd", "price_source": "catalog", "catalog_material_id": "gach-lat-nen:b"},
            {"ref": "BG!R2", "field": "unit_price_vnd", "value": "190.000", "price_source": "user"},
            {"ref": "BG!R2", "field": "brand", "value": ""},  # bỏ sửa trước đó
            {"ref": "BG!R3", "field": "unit_price_vnd", "price_source": "catalog", "catalog_material_id": "khong-co"},
        ]),
    ])
    prev = {"mappings": [{"sheet": "BG", "first_row": 2, "last_row": 3, "columns": {"name": 1, "unit_price": 3}}],
            "patches": [{"ref": "BG!R2", "field": "brand", "value": "Viglacera"}], "excluded": ["BG!R4"]}
    r = MaterialImporter(llm, LIB, catalog).chat(ImportChatRequest(
        document=DOC, text="dòng 1 giá 190.000, dòng chống trơn lấy giá Sở XD", **prev,
        preview=[{"ref": "BG!R3", "name": "Gạch chống trơn", "issues": ["Thiếu đơn giá"]}], preview_total=2, preview_ok=1))
    assert r.ready and r.tool_calls == 1 and len(r.mappings) == 1 and r.excluded == ["BG!R4"]
    got = {(p.ref, p.field): p for p in r.patches}
    assert got[("BG!R3", "unit_price_vnd")].catalog_material_id == "gach-lat-nen:b"
    assert got[("BG!R2", "unit_price_vnd")].value == "190000"
    assert ("BG!R2", "brand") not in got
    assert any("khong-co" in d for d in r.dropped)
    # Bảng đã dựng (dòng còn lỗi) được gửi cho AI.
    assert "Thiếu đơn giá" in llm.calls[0][1][-1].text


def test_api_endpoint(monkeypatch, catalog):
    monkeypatch.setattr(main, "_provider", FakeProvider([reply(message="Xin chào", ready=False), reply(message="Xin chào", ready=False)]))
    monkeypatch.setattr(main, "CatalogClient", lambda *a, **k: catalog)
    r = TestClient(main.app).post("/material-import/chat", json={"document": DOC, "event": "start"})
    assert r.status_code == 200 and r.json()["message"] == "Xin chào" and r.json()["mappings"] == []


def test_nudges_once_when_mappings_missing_then_accepts_second_reply(catalog):
    """C6 [2]: lượt đầu thiếu mappings → nhắc đúng 1 lần trong tin nhắn tool, lượt 2 có mappings."""
    llm = FakeProvider([
        reply(message="File này thuộc nhóm nào?", ready=False),
        reply(
            message="Đã ghép cột tạm.",
            mappings=[{"sheet": "BG", "first_row": 2, "columns": {"name": 1, "unit_price": 3}}],
            ready=False,
        ),
    ])
    r = MaterialImporter(llm, LIB, catalog).chat(ImportChatRequest(document=DOC, event="start"))
    assert len(llm.calls) == 2
    assert len(r.mappings) == 1
    assert "Thiếu mappings" in llm.calls[1][1][-1].tool_results[0].content["error"]


def test_missing_mappings_twice_forces_ready_false_and_dropped(catalog):
    """C6 [2]: nhắc 1 lần vẫn không có mappings → ready=False và dropped có lý do."""
    llm = FakeProvider([
        reply(message="Chưa hiểu.", ready=True),
        reply(message="Vẫn hỏi tiếp.", ready=True),
    ])
    r = MaterialImporter(llm, LIB, catalog).chat(ImportChatRequest(document=DOC, event="start"))
    assert len(llm.calls) == 2
    assert r.mappings == []
    assert r.ready is False
    assert any("Chưa ghép được cột nào" in d for d in r.dropped)


def test_does_not_nudge_when_previous_mappings_exist(catalog):
    """C6 [2]: lượt sau đã có req.mappings, AI không gửi mappings → không nhắc và giữ mappings cũ."""
    llm = FakeProvider([reply(message="Cần thêm thông tin.", ready=False)])
    prev = [{"sheet": "BG", "first_row": 2, "columns": {"name": 1, "unit_price": 3}}]
    r = MaterialImporter(llm, LIB, catalog).chat(ImportChatRequest(document=DOC, text="?", mappings=prev))
    assert len(llm.calls) == 1
    assert len(r.mappings) == 1 and r.mappings[0].sheet == "BG"
