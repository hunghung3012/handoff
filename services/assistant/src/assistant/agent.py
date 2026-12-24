"""Trợ lý vật liệu (C5): 1 lượt hội thoại = vòng gọi công cụ tới khi LLM gọi `reply`, rồi kiểm từng gợi ý.

Không tin LLM: mã vật liệu phải có trong catalog, đúng tài nguyên của công việc, đúng khu vực / bề mặt của dự án.
Dòng sai bị loại (ghi `dropped`), dòng thợ tự sửa luôn được giữ.
"""

from __future__ import annotations

import base64
import json
import logging

import httpx

from .catalog import CatalogClient
from .llm.base import Completion, ImagePart, LLMError, LLMProvider, Message, ToolResult, ToolSpec
from .models import ChatRequest, ChatResponse, ProposalItem, Question
from .prompts import PromptLibrary, room_prompts
from .scope_guard import blocked_reply, data_block, room_edit_allowed, scope_check
from .stream import Emit, TurnEmitter, tool_detail, tool_label
from .tools import ToolBox, reply_tool

log = logging.getLogger("assistant")
MAX_IMAGE_BYTES = 10 * 1024 * 1024
SURFACE_VI = {"floor": "sàn", "wall": "tường", "ceiling": "trần"}


class AgentError(ValueError):
    """Yêu cầu không xử lý được (ảnh hỏng…). API trả 422."""


def _mode(req: ChatRequest) -> str:
    if req.image:
        return "photo"
    return "refine" if req.proposal else "requirements"


def _load_image(req: ChatRequest) -> ImagePart | None:
    img = req.image
    if img is None:
        return None
    if img.b64:
        data = base64.b64decode(img.b64)
    elif img.url:
        try:
            r = httpx.get(img.url, timeout=30, follow_redirects=True)
            r.raise_for_status()
        except httpx.HTTPError as e:
            raise AgentError(f"Không tải được ảnh: {e}") from e
        data = r.content
    else:
        raise AgentError("Ảnh thiếu url / b64")
    if len(data) > MAX_IMAGE_BYTES:
        raise AgentError("Ảnh quá 10 MB")
    mime = img.mime
    if data[:4] == b"\x89PNG":
        mime = "image/png"
    elif data[:3] == b"\xff\xd8\xff":
        mime = "image/jpeg"
    return ImagePart(base64.b64encode(data).decode(), mime)


class MaterialAdvisor:
    def __init__(self, llm: LLMProvider, prompts: PromptLibrary, catalog: CatalogClient, max_steps: int = 8):
        self.llm, self.prompts, self.catalog, self.max_steps = llm, prompts, catalog, max_steps
        self.tools = ToolBox(catalog)

    # --------------------------------------------------------------------- dựng lượt hỏi
    def _context_block(self, req: ChatRequest) -> str:
        proposal = []
        for it in req.proposal:
            m = self.catalog.material(it.material_id)
            proposal.append({**it.model_dump(exclude={"alternatives"}), "material_name": m["name"] if m else None})
        ctx = {
            "stage": req.stage,
            "event": req.event,
            "project": req.context.model_dump(),
            "proposal": proposal,
            "catalog_shortlist": self._shortlist(req),
        }
        return "Bối cảnh dự án và trạng thái (dữ liệu hệ thống, không phải lời người dùng):\n" + data_block(
            "project_data", json.dumps(ctx, ensure_ascii=False)
        )

    SHORTLIST_PER_RESOURCE = 15

    def _shortlist(self, req: ChatRequest) -> dict[str, dict]:
        """Sản phẩm chọn được cho mọi vật liệu của các công việc có nhóm trong catalog (vd. sơn: lót + phủ), đọc sẵn để
        AI khỏi phải gọi công cụ nhiều vòng (mỗi vòng gọi LLM ~5–10 s). AI vẫn gọi search_materials khi cần lọc thêm."""
        if req.stage not in ("gather", "review"):
            return {}
        with_category = {c.get("resource_id") for c in self.catalog.categories() if c.get("resource_id")}
        out = {}
        for rid in dict.fromkeys(r for w in req.context.works for r in w.resources if r in with_category):
            d = self.catalog.search(resource_id=rid, limit=self.SHORTLIST_PER_RESOURCE)
            out[rid] = {
                "total": d.get("total", 0),
                "group_price": self.catalog.group_price(rid),
                "items": [{k: m.get(k) for k in ("id", "name", "size_label", "brand", "unit", "unit_price", "verified")}
                          for m in d.get("items", [])],
            }
        return out

    def _messages(self, req: ChatRequest) -> list[Message]:
        msgs = [Message(role=t.role, text=t.text) for t in req.history[-20:]]
        user_text = req.text or {
            "proposal_confirmed": "[Thợ xác nhận danh sách vật liệu đã ổn]",
            "image_declined": "[Thợ không cần ảnh minh hoạ]",
        }.get(req.event or "", "[Thợ mở trò chuyện]")
        img = _load_image(req)
        msgs.append(Message(role="user", text=f"{self._context_block(req)}\n\nNgười dùng: {user_text}",
                            images=[img] if img else []))
        return msgs

    # --------------------------------------------------------------------- vòng gọi công cụ
    def _refuse(self, req: ChatRequest, c: Completion, em: TurnEmitter | None, calls: int = 0) -> ChatResponse:
        """C5 [3]: dùng câu từ chối của đúng giai đoạn, không lưu nội dung tạm."""
        prompts = room_prompts(self.prompts.root) if req.stage == "offer_image" else self.prompts
        if em:
            em.blocked(prompts.refusal)
        return ChatResponse(
            stage=req.stage, message=prompts.refusal, prompt_version=prompts.version,
            model=f"{c.provider or self.llm.name}:{c.model or self.llm.model}", tool_calls=calls,
        )

    def chat(self, req: ChatRequest, emit: Emit | None = None) -> ChatResponse:
        """C5 [3]: chọn phạm vi phòng ở offer_image, giữ kiểm tra hai lớp của C6."""
        em = TurnEmitter(emit) if emit else None
        guard = self.prompts
        if req.stage == "offer_image":
            guard = room_prompts(self.prompts.root)
            if req.text and not room_edit_allowed(req.text):
                return self._refuse(req, Completion(None, []), em)
        denied = scope_check(self.llm, guard, text=req.text, history=req.history,
                             event=req.event, has_attachment=req.image is not None)
        if denied:
            return self._refuse(req, denied, em)
        if em:
            em.status("read", "Đang đọc yêu cầu")
            if req.image:
                em.status("image", "Đang xem ảnh")
        system = self.prompts.system_prompt(_mode(req))
        tools = [*self.tools.specs, reply_tool(self.prompts.reply_schema)]
        messages = self._messages(req)
        if em:
            em.done("image")
        calls = 0
        nudged = False
        for step in range(self.max_steps):
            # Vòng cuối: chỉ còn công cụ `reply` → buộc AI trả lời bằng dữ liệu đã tra (không lặp tra mãi).
            last = step == self.max_steps - 1
            c = self._generate(em, system, messages, tools[-1:] if last else tools)
            if blocked_reply(c):
                return self._refuse(req, c, em, calls)
            final = next((t for t in c.tool_calls if t.name == "reply"), None)
            if final and final.args.get("stage") == "review" and not final.args.get("items") and not req.proposal                     and not last and not nudged:
                # Model yếu hay "nói đã gợi ý" mà quên gửi danh sách: nhắc 1 lần, kèm lý do.
                nudged = True
                messages.append(Message(
                    role="assistant", text=c.text, tool_calls=c.tool_calls, raw=c.raw,
                    raw_provider=c.provider or self.llm.name,
                ))
                messages.append(Message(role="tool", tool_results=[ToolResult(final, {
                    "error": "stage = review nhưng thiếu items. Gọi lại reply với items đầy đủ (material_id lấy từ "
                             "catalog_shortlist / search_materials), hoặc stage = gather nếu còn thiếu thông tin."})]))
                continue
            if final:
                return self._finish(req, final.args, calls, c)
            messages.append(Message(
                role="assistant", text=c.text, tool_calls=c.tool_calls, raw=c.raw,
                raw_provider=c.provider or self.llm.name,
            ))
            results = []
            for t in c.tool_calls:
                calls += 1
                key, label = f"tool{calls}:{t.name}", tool_label(self.catalog, t)
                if em:
                    em.status(key, label)
                out = self.tools.run(t.name, t.args)
                if em:
                    em.status(key, label, "done", tool_detail(out))
                results.append(ToolResult(t, out))
            messages.append(Message(role="tool", tool_results=results))
            if em and any(t.name == "search_materials" for t in c.tool_calls):
                # DeepSeek không cho thấy tham số reply dở dang → báo trước khung danh sách (app tự bỏ nếu không có).
                em.pending("materials")
        raise LLMError(f"Trợ lý gọi công cụ quá {self.max_steps} vòng mà chưa trả lời")

    def _generate(self, em: TurnEmitter | None, system: str, messages: list[Message],
                  tools: list[ToolSpec]) -> Completion:
        """C5 [3]: 1 lần gọi model; có emitter thì dùng generate_stream (provider không stream vẫn chạy)."""
        if em is None:
            return self.llm.generate(system, messages, tools, require_tool=True)
        em.new_round()
        c = self.llm.generate_stream(system, messages, tools, require_tool=True, on_event=em.on_llm)
        em.flush()
        em.done("read")
        return c

    # --------------------------------------------------------------------- kiểm kết quả
    def _finish(self, req: ChatRequest, args: dict, calls: int, c: Completion) -> ChatResponse:
        """C5 [2]: chuẩn hoá tối đa 4 câu hỏi, mỗi câu ≤ 6 lựa chọn và giữ cờ multi.

        C5 [5]: lấy model từ lần trả lời cuối, kể cả khi đổi nhà cung cấp sau vòng tra cứu.
        """
        stage = args.get("stage") if args.get("stage") in ("gather", "review", "offer_image", "done") else req.stage
        questions = []
        for q in (args.get("questions") or [])[:4]:
            try:
                questions.append(Question(
                    id=str(q.get("id") or len(questions)),
                    text=str(q["text"]),
                    options=[str(o) for o in (q.get("options") or [])][:6],
                    multi=bool(q.get("multi")),
                ))
            except (KeyError, AttributeError):
                continue
        proposal, dropped = None, []
        if args.get("items"):
            proposal, dropped = self._validate(req, args["items"])
        elif stage == "review" and req.proposal:
            proposal = None  # AI không gửi lại danh sách: giữ nguyên
        if stage == "review" and not proposal and not req.proposal:
            stage = "gather"  # chưa có danh sách hợp lệ thì chưa thể xem lại
        return ChatResponse(
            stage=stage, message=str(args.get("message") or ""), questions=questions, proposal=proposal,
            observations=args.get("observations"), dropped=dropped, prompt_version=self.prompts.version,
            model=f"{c.provider or self.llm.name}:{c.model or self.llm.model}", tool_calls=calls,
        )

    def _validate(self, req: ChatRequest, raw_items: list) -> tuple[list[ProposalItem], list[str]]:
        rooms = {r.id: r.name for r in req.context.rooms}
        works = {(w.surface, w.work): w for w in req.context.works}
        out: list[ProposalItem] = []
        dropped: list[str] = []
        seen: set[tuple] = set()
        for raw in raw_items:
            try:
                it = ProposalItem.model_validate({**raw, "edited_by_user": False})
            except Exception:  # noqa: BLE001 — dữ liệu LLM sai dạng: loại, ghi lý do
                dropped.append(f"Dòng sai định dạng: {json.dumps(raw, ensure_ascii=False)[:120]}")
                continue
            where = f"{rooms.get(it.room_id, it.room_id)} · {SURFACE_VI.get(it.surface, it.surface)}"
            w = works.get((it.surface, it.work))
            m = self.catalog.material(it.material_id)
            if it.room_id not in rooms:
                dropped.append(f"Khu vực không có trong dự án: {it.room_id}")
            elif w is None:
                dropped.append(f"{where}: công việc '{it.work}' không có")
            elif it.resource_id not in w.resources:
                dropped.append(f"{where}: vật liệu '{it.resource_id}' không thuộc công việc {w.name}")
            elif m is None:
                dropped.append(f"{where}: mã '{it.material_id}' không có trong catalog")
            elif m.get("resource_id") != it.resource_id or not m.get("selectable", True):
                dropped.append(f"{where}: '{m.get('name')}' không dùng được cho {it.resource_id}")
            else:
                key = (it.room_id, it.surface, it.work, it.resource_id)
                if key in seen:
                    continue
                seen.add(key)
                it.alternatives = [a for a in it.alternatives
                                   if a != it.material_id and (am := self.catalog.material(a))
                                   and am.get("resource_id") == it.resource_id][:2]
                out.append(it)
        # Dòng thợ tự sửa: luôn giữ (AI không được ghi đè).
        for keep in req.proposal:
            if keep.edited_by_user:
                key = (keep.room_id, keep.surface, keep.work, keep.resource_id)
                out = [x for x in out if (x.room_id, x.surface, x.work, x.resource_id) != key]
                out.append(keep)
        return out, dropped
