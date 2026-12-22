"""C5 [3]: sự kiện tiến trình của 1 lượt trợ lý gửi gateway (NDJSON, 1 dòng JSON / sự kiện).

Tên gần với giao thức UI stream của Vercel AI SDK (`text-delta`, `reasoning-delta`, phần dữ liệu riêng):
```
{"type":"status","key":"…","text":"Đang tra Gạch lát nền","state":"running"|"done","detail":"12 mẫu"}
{"type":"thinking","delta":"…"}
{"type":"text","delta":"…"}
{"type":"pending","block":"materials"|"inquiry"|"import_table","text":"Đang lập danh sách vật liệu…"}
{"type":"blocked","message":"…"}
{"type":"final","response":{…ChatResponse / ImportChatResponse…}}
{"type":"error","message":"…","status":503}
```
`final` / `error` luôn là dòng cuối.
"""

from __future__ import annotations

import json
import logging
import queue
import threading
import time
from collections.abc import Callable, Iterator

from pydantic import BaseModel

from .catalog import CatalogClient, CatalogError
from .llm.base import LLMError, StreamEvent, ToolCall
from .llm.partial_json import ReplyWatcher

log = logging.getLogger("assistant")

Emit = Callable[[dict], None]

PENDING_TEXT = {
    "materials": "Đang lập danh sách vật liệu…",
    "inquiry": "Đang soạn câu hỏi…",
    "import_table": "Đang dựng bảng vật liệu…",
}
THINKING_EVERY_S = 0.15


class TurnEmitter:
    """C5 [3]: biến sự kiện của provider + bước công cụ của agent thành sự kiện gửi gateway.

    - `thinking`: gom tối đa 1 lần / 150 ms;
    - tham số công cụ `reply` → `ReplyWatcher` → `text` (chỉ phần mới, không lặp qua các vòng) + `pending`;
    - `pending` mỗi khối phát 1 lần / lượt;
    - chữ thường của model (`content`, không qua `reply`) **không** phát: luồng không stream cũng bỏ chữ này (provider
      nhắc gọi công cụ), và chạy thật Haiku có lượt viết cả JSON trả lời vào đây → app hiện JSON thô (C5 [3] sửa).
    """

    def __init__(self, emit: Emit, *, blocks: dict[str, str] | None = None, review_block: str | None = "materials",
                 clock: Callable[[], float] = time.monotonic):
        self._send, self._blocks, self._review_block, self._clock = emit, blocks, review_block, clock
        self._started = False
        self._thinking, self._last_flush = "", 0.0
        self._watcher: ReplyWatcher | None = None
        self._reply_sent = ""      # chữ lời nhắn reply đã phát (qua mọi vòng)
        self._pending: set[str] = set()
        self._open: dict[str, tuple[str, str | None]] = {}  # status đang chạy: key → (text, detail)

    def _emit(self, event: dict) -> None:
        self._started = True
        self._send(event)

    def blocked(self, message: str) -> None:
        """C6 [2b]: báo app bỏ phần tạm của lượt đã bắt đầu. Chặn trước sự kiện đầu chỉ cần final."""
        if self._started:
            self._emit({"type": "blocked", "message": message})

    # ------------------------------------------------------------------ bước
    def status(self, key: str, text: str, state: str = "running", detail: str | None = None) -> None:
        self.flush()
        ev = {"type": "status", "key": key, "text": text, "state": state}
        if detail:
            ev["detail"] = detail
        if state == "running":
            self._open[key] = (text, detail)
        else:
            self._open.pop(key, None)
        self._emit(ev)

    def done(self, key: str, detail: str | None = None) -> None:
        """Đóng 1 bước đang chạy (không có thì bỏ qua)."""
        if key in self._open:
            text, old = self._open[key]
            self.status(key, text, "done", detail or old)

    def pending(self, block: str) -> None:
        if block in self._pending:
            return
        self._pending.add(block)
        self.flush()
        self._emit({"type": "pending", "block": block, "text": PENDING_TEXT.get(block, "Đang soạn…")})

    # ------------------------------------------------------------------ 1 lần gọi model
    def new_round(self) -> None:
        """Trước mỗi lần gọi model: tham số reply của vòng mới đọc lại từ đầu."""
        self._watcher = None

    def on_llm(self, ev: StreamEvent) -> None:
        # Model đã bắt đầu trả lời → bước "Đang đọc yêu cầu" xong (không để vòng xoay chạy song song với chữ).
        self.done("read")
        if ev.kind == "thinking":
            self._thinking += ev.delta
            if self._clock() - self._last_flush >= THINKING_EVERY_S:
                self.flush()
        elif ev.kind == "tool_args" and ev.tool_name == "reply":
            if self._watcher is None:
                self._watcher = ReplyWatcher(self._blocks, review_block=self._review_block)
            r = self._watcher.feed(ev.delta)
            for b in r.pending:
                self.pending(b)
            # C6 [2b]: scope có thể đến sau message. Phát cả phần đã đọc ngay khi được phép.
            if self._watcher.scope == "in":
                self._reply_text(self._watcher.text)

    def _reply_text(self, full: str) -> None:
        """Chỉ phát phần lời nhắn dài hơn phần đã phát (vòng nhắc lại cùng lời nhắn không phát lặp)."""
        if len(full) <= len(self._reply_sent) or not full.startswith(self._reply_sent):
            return
        self.flush()
        self._emit({"type": "text", "delta": full[len(self._reply_sent):]})
        self._reply_sent = full

    def flush(self) -> None:
        if self._thinking:
            self._last_flush = self._clock()
            text, self._thinking = self._thinking, ""
            self._emit({"type": "thinking", "delta": text})


def tool_label(catalog: CatalogClient, t: ToolCall) -> str:
    """C5 [3]: nhãn bước công cụ theo tên nhóm vật liệu trong catalog (không ghi cứng). Dùng chung C5 / C6."""
    if t.name == "search_materials":
        rid, cat = t.args.get("resource_id"), t.args.get("category")
        for c in catalog.categories():
            name = c.get("name")
            if name and ((rid and c.get("resource_id") == rid) or (cat and cat in (c.get("id"), name))):
                return f"Đang tra {name}"
        # C6 [2b]: không phát tham số tự do của model trước khi kiểm reply.scope.
        return "Đang tra catalog"
    if t.name == "list_material_categories":
        return "Đang xem các nhóm vật liệu"
    if t.name == "get_material":
        return "Đang xem chi tiết sản phẩm"
    return "Đang tra catalog"


def tool_detail(out: dict) -> str | None:
    """C5 [3]: chữ phụ của bước công cụ ("12 mẫu")."""
    if "error" in out:
        return "không tra được"
    if "total" in out:
        return f"{out['total']} mẫu"
    if isinstance(out.get("items"), list):
        return f"{len(out['items'])} nhóm"
    return None


def error_event(e: Exception) -> dict:
    """Cùng mã + nội dung `detail` như endpoint JSON (/chat, /material-import/chat)."""
    from .agent import AgentError  # tránh import vòng

    if isinstance(e, AgentError):
        return {"type": "error", "status": 422, "message": str(e)}
    if isinstance(e, LLMError | CatalogError):
        return {"type": "error", "status": 503, "message": f"Trợ lý AI tạm thời không trả lời được: {e}"}
    return {"type": "error", "status": 500, "message": f"Lỗi trợ lý không mong muốn ({type(e).__name__})"}


def ndjson_lines(work: Callable[[Emit], BaseModel]) -> Iterator[bytes]:
    """C5 [3]: chạy `work(emit)` ở thread riêng, trả từng dòng NDJSON ngay khi có (dòng cuối: final / error)."""
    q: queue.Queue[dict | None] = queue.Queue()

    def run() -> None:
        try:
            resp = work(q.put)
            q.put({"type": "final", "response": resp.model_dump(mode="json")})
        except Exception as e:
            if isinstance(e, LLMError | CatalogError):
                log.error("%s", e)
            elif not isinstance(e, ValueError):
                log.exception("Lỗi không mong muốn (stream)")
            q.put(error_event(e))
        finally:
            q.put(None)

    threading.Thread(target=run, name="assistant-stream", daemon=True).start()
    while (ev := q.get()) is not None:
        yield (json.dumps(ev, ensure_ascii=False) + "\n").encode()
