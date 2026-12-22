"""C5 [2]: đọc JSON tham số công cụ `reply` khi còn dở dang → lời nhắn chạy dần + báo khối tổng thể sắp có.

Dùng `pydantic_core.from_json(..., allow_partial="trailing-strings")` (cùng ý `partial-json` của Vercel AI SDK):
chuỗi cuối còn dở vẫn đọc được, khoá / giá trị chưa xong bị bỏ qua.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from pydantic_core import from_json

# Khoá trong tham số reply → khối tổng thể (không chạy dần, app hiện khung xương).
CHAT_BLOCKS = {"items": "materials", "questions": "inquiry"}


@dataclass
class WatchResult:
    text: str = ""                                    # phần đuôi mới của `message` (rỗng nếu không có)
    pending: list[str] = field(default_factory=list)  # khối mới thấy lần đầu


class ReplyWatcher:
    """C5 [2]: nhận từng mảnh JSON của công cụ reply; trả phần chữ mới của `message` và khối mới thấy lần đầu.

    Không bao giờ phát lại chữ đã phát. Nếu `message` đổi khác phần đã phát (không phải nối thêm) thì dừng phát chữ,
    câu trả lời cuối (`final`) vẫn đúng.
    """

    def __init__(self, blocks: dict[str, str] | None = None, *, review_block: str | None = "materials",
                 message_key: str = "message"):
        self._blocks = CHAT_BLOCKS if blocks is None else blocks
        self._review_block = review_block
        self._key = message_key
        self._buf = ""
        self.scope: str | None = None
        self._sent = ""
        self._broken = False
        self._seen: set[str] = set()

    def feed(self, delta: str) -> WatchResult:
        self._buf += delta
        out = WatchResult()
        try:
            data = from_json(self._buf, allow_partial="trailing-strings")
        except ValueError:
            return out  # chưa đọc được (vd. mới có "{"): chờ mảnh sau
        if not isinstance(data, dict):
            return out
        # C6 [2b]: chỉ nhận scope khi đã đóng chuỗi. "in" có thể mới là đầu của "invalid".
        scope = data.get("scope")
        if self.scope != "out" and scope != self.scope:
            if scope in ("in", "out"):
                scope = from_json(self._buf, allow_partial=True).get("scope")
            self.scope = scope if scope in ("in", "out") else None
        msg = data.get(self._key)
        if isinstance(msg, str) and not self._broken and len(msg) > len(self._sent):
            if msg.startswith(self._sent):
                out.text, self._sent = msg[len(self._sent):], msg
            else:
                self._broken = True
        found = [b for k, b in self._blocks.items() if k in data]
        if self._review_block and data.get("stage") == "review":
            found.append(self._review_block)
        for b in found:
            if b not in self._seen:
                self._seen.add(b)
                out.pending.append(b)
        return out

    @property
    def text(self) -> str:
        """Toàn bộ chữ đã phát."""
        return self._sent
