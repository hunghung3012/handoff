"""Agent với não giả: vòng gọi công cụ, kiểm gợi ý, giữ dòng thợ sửa, prompt đúng chế độ."""

import base64

import pytest
from conftest import CTX, InScopeFake

from assistant.agent import MaterialAdvisor
from assistant.config import get_settings
from assistant.llm.base import Completion, ToolCall
from assistant.models import ChatRequest
from assistant.prompts import get_library

LIB = get_library(get_settings().prompts_dir)


def reply(**args):
    return Completion(text=None, tool_calls=[ToolCall("reply", {"scope": "in", **args})])


def advisor(catalog, script):
    llm = InScopeFake(script)
    return MaterialAdvisor(llm, LIB, catalog), llm


@pytest.mark.parametrize("via_reply", [True, False])
def test_model_from_final_completion(catalog, via_reply):
    """C5 [5]: Codex tra cứu, gateway trả lời bằng reply hoặc chữ thường."""
    search = Completion(None, [ToolCall("list_material_categories", {})], provider="codex", model="astra")
    final = reply(stage="gather", message="Đã tra") if via_reply else Completion("Đã tra", [])
    final.provider, final.model = "gateway", "deepseek-v4.1-flash"
    a, _ = advisor(catalog, [search, final])
    r = a.chat(ChatRequest(context=CTX, text="Có những nhóm nào?"))
    assert r.tool_calls == 1 and r.message == ("Đã tra" if via_reply else LIB.refusal)
    assert r.model == "gateway:deepseek-v4.1-flash"


def test_gather_asks_questions_with_options(catalog):
    a, llm = advisor(catalog, [reply(stage="gather", message="Cần thêm thông tin",
                                     questions=[{"id": "budget", "text": "Phân khúc?", "options": ["Tiết kiệm", "Trung bình"]}])])
    r = a.chat(ChatRequest(context=CTX, text="Gợi ý giúp"))
    assert r.stage == "gather" and r.questions[0].options == ["Tiết kiệm", "Trung bình"]
    assert r.proposal is None and r.prompt_version == LIB.version and r.model == "fake:fake-1"
    system, msgs, tools = llm.calls[0]
    assert "cố vấn vật liệu" in system and "tư vấn theo yêu cầu" in system
    assert {t.name for t in tools} == {"search_materials", "list_material_categories", "get_material", "reply"}
    # Ngữ cảnh: dự án + danh sách rút gọn từ catalog (AI khỏi phải tra nhiều vòng).
    assert "Nhà anh An" in msgs[-1].text and "gach-lat-nen:a" in msgs[-1].text


def test_tool_loop_then_valid_items_kept_invalid_dropped(catalog):
    items = [
        {"room_id": "r1", "surface": "floor", "work": "tile", "resource_id": "tile_floor", "material_id": "gach-lat-nen:a",
         "reason": "Vân đá sáng", "alternatives": ["gach-lat-nen:b", "khong-co", "gach-op-tuong:c"]},
        {"room_id": "r2", "surface": "floor", "work": "tile", "resource_id": "tile_floor", "material_id": "bia-dat:x", "reason": "?"},
        {"room_id": "r2", "surface": "floor", "work": "tile", "resource_id": "tile_floor", "material_id": "gach-op-tuong:c", "reason": "?"},
        {"room_id": "r9", "surface": "floor", "work": "tile", "resource_id": "tile_floor", "material_id": "gach-lat-nen:b", "reason": "?"},
        {"room_id": "r2", "surface": "wall", "work": "paint", "resource_id": "paint_interior", "material_id": "gach-lat-nen:b", "reason": "?"},
        {"room_id": "r2", "surface": "wall", "work": "tile", "resource_id": "mortar_bed", "material_id": "gach-op-tuong:c", "reason": "?"},
    ]
    script = [
        Completion(text=None, tool_calls=[ToolCall("search_materials", {"resource_id": "tile_floor", "query": "van da"})]),
        reply(stage="review", message="Đề xuất", items=items),
    ]
    a, llm = advisor(catalog, script)
    r = a.chat(ChatRequest(context=CTX, text="Trung bình, vân đá"))
    assert r.tool_calls == 1 and catalog.searches[-1]["query"] == "van da"
    # Lượt 2 gửi lại kết quả công cụ cho LLM.
    assert llm.calls[1][1][-1].role == "tool"
    assert r.stage == "review" and [i.material_id for i in r.proposal] == ["gach-lat-nen:a"]
    assert r.proposal[0].alternatives == ["gach-lat-nen:b"]  # bỏ mã không có / sai tài nguyên
    assert len(r.dropped) == 5
    assert any("không có trong catalog" in d for d in r.dropped)
    assert any("Khu vực không có" in d for d in r.dropped)
    assert any("không dùng được cho tile_floor" in d for d in r.dropped)


def test_user_edited_lines_are_never_overwritten(catalog):
    mine = {"room_id": "r2", "surface": "floor", "work": "tile", "resource_id": "tile_floor", "material_id": "gach-lat-nen:b",
            "edited_by_user": True}
    ai = [{"room_id": "r2", "surface": "floor", "work": "tile", "resource_id": "tile_floor", "material_id": "gach-lat-nen:a", "reason": "x"},
          {"room_id": "r1", "surface": "floor", "work": "tile", "resource_id": "tile_floor", "material_id": "gach-lat-nen:a", "reason": "x"}]
    a, llm = advisor(catalog, [reply(stage="review", message="ok", items=ai)])
    r = a.chat(ChatRequest(context=CTX, stage="review", proposal=[mine], text="Phòng khách lấy vân đá"))
    by_room = {i.room_id: i for i in r.proposal}
    assert by_room["r2"].material_id == "gach-lat-nen:b" and by_room["r2"].edited_by_user
    assert "chỉnh danh sách" in llm.calls[0][0]  # chế độ refine


def test_confirm_event_and_photo_mode(catalog):
    a, llm = advisor(catalog, [reply(stage="offer_image", message="Tạo ảnh?", questions=[{"id": "image", "text": "Tạo ảnh?", "options": ["Có, tạo ảnh", "Không cần"]}])])
    r = a.chat(ChatRequest(context=CTX, stage="review", event="proposal_confirmed",
                           proposal=[{"room_id": "r1", "surface": "floor", "work": "tile", "resource_id": "tile_floor", "material_id": "gach-lat-nen:a"}]))
    assert r.stage == "offer_image" and r.proposal is None
    assert "Thợ xác nhận danh sách" in llm.calls[0][1][-1].text

    png = base64.b64encode(b"\x89PNG\r\n\x1a\n...").decode()
    a2, llm2 = advisor(catalog, [reply(stage="gather", message="Gạch vân gỗ", observations="Ước lượng: vân gỗ sồi 15x80")])
    r2 = a2.chat(ChatRequest(context=CTX, image={"b64": png}, text="Tìm gạch giống ảnh"))
    assert r2.observations.startswith("Ước lượng")
    msg = llm2.calls[0][1][-1]
    assert msg.images[0].mime == "image/png" and "gửi ảnh vật liệu" in llm2.calls[0][0]


def test_review_without_valid_items_falls_back_to_gather(catalog):
    a, _ = advisor(catalog, [reply(stage="review", message="x", items=[{"room_id": "r1", "surface": "floor", "work": "tile",
                                                                     "resource_id": "tile_floor", "material_id": "bia", "reason": "?"}])])
    r = a.chat(ChatRequest(context=CTX, text="..."))
    assert r.stage == "gather" and r.proposal == [] and r.dropped


def test_last_step_only_offers_reply_tool(catalog):
    search = Completion(text=None, tool_calls=[ToolCall("search_materials", {"query": "x"})])
    llm = InScopeFake(lambda system, msgs: search if len(llm.calls) < 3 else reply(stage="gather", message="Đã tra xong"))
    a = MaterialAdvisor(llm, LIB, catalog, max_steps=3)
    r = a.chat(ChatRequest(context=CTX, text="..."))
    assert r.message == "Đã tra xong"
    assert [t.name for t in llm.calls[-1][2]] == ["reply"]


def test_review_without_items_is_nudged_once(catalog):
    item = {"room_id": "r1", "surface": "floor", "work": "tile", "resource_id": "tile_floor", "material_id": "gach-lat-nen:a", "reason": "x"}
    a, llm = advisor(catalog, [reply(stage="review", message="Tôi đã chọn xong"), reply(stage="review", message="Đây ạ", items=[item])])
    r = a.chat(ChatRequest(context=CTX, text="gợi ý"))
    assert r.stage == "review" and len(r.proposal) == 1
    assert "thiếu items" in llm.calls[1][1][-1].tool_results[0].content["error"]


def test_confirmed_room_condition_reaches_llm_and_prompt_explains_it(catalog):
    """B6: tình trạng khu vực đã xác nhận đi vào bối cảnh; prompt dặn chỉ gợi ý bằng công việc có trong catalog."""
    import copy

    ctx = copy.deepcopy(CTX)
    ctx["rooms"][0]["condition"] = {
        "confirmed_at": "2026-12-17T12:00:00Z",
        "photos": 2,
        "defects": [{"label": "Minor_Crack", "name": "Nứt nhỏ (nứt chân chim)", "photos": 2, "regions": 3,
                     "max_confidence": 0.91}],
    }
    a, llm = advisor(catalog, [reply(stage="gather", message="Phòng có nứt nhỏ, cần bả lại")])
    a.chat(ChatRequest(context=ctx, text="Gợi ý sơn"))
    system, msgs, _ = llm.calls[0]
    assert "Nứt nhỏ (nứt chân chim)" in msgs[-1].text and '"regions": 3' in msgs[-1].text
    assert "Tình trạng khu vực" in system and "không bịa mã công việc" in system


def test_questions_limit_4_options_6_multi_and_prompt_160(catalog):
    """C5 [2]: giữ tối đa 4 câu hỏi, 6 lựa chọn, cờ multi và nạp prompt 1.6.0."""
    questions = [
        {"id": "q1", "text": "Phong cách?", "multi": True, "options": ["A", "B", "C", "D", "E", "F", "G"]},
        {"id": "q2", "text": "Phân khúc?", "options": ["Tiết kiệm", "Trung bình", "Cao cấp"]},
        {"id": "q3", "text": "Tông màu?", "multi": False, "options": ["Sáng", "Tối", "Trung tính"]},
        {"id": "q4", "text": "Độ bóng?", "options": ["Bóng", "Mờ", "Nhám"]},
        {"id": "q5", "text": "Câu thứ 5 bị cắt", "options": ["1", "2", "3"]},
    ]
    a, llm = advisor(catalog, [reply(stage="gather", message="Chào anh", questions=questions)])
    r = a.chat(ChatRequest(context=CTX, text="Xin chào"))
    assert r.prompt_version == "material-advisor/1.6.0"
    assert LIB.version == "material-advisor/1.6.0"
    assert len(r.questions) == 4
    assert [q.id for q in r.questions] == ["q1", "q2", "q3", "q4"]
    assert r.questions[0].options == ["A", "B", "C", "D", "E", "F"]
    assert r.questions[0].multi is True
    assert r.questions[1].multi is False
    assert r.questions[2].multi is False
    system, _, _ = llm.calls[0]
    assert "confirm_brief" in system and "chưa có số đo" in system
