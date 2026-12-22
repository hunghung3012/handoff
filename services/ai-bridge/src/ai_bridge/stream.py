"""C5 [3]: chuyển delta JSONL thành SSE Chat Completions ngay trong lượt Codex."""

import json
import time
from uuid import uuid4

from fastapi.responses import StreamingResponse
from pydantic_core import from_json
from starlette.types import Send

from .codex import CodexPool
from .openai_types import BridgeError, ChatRequest


def _suffix(sent: str, current: str) -> str:
    """C5 [3]: chỉ nối thêm dữ liệu, không phát lại hay ghi đè mảnh đã gửi."""
    if not current.startswith(sent):
        raise BridgeError(502, "invalid_response", "Phản hồi Codex khác nội dung đã phát")
    return current[len(sent):]


class _Deltas:
    """C5 [3]: tách text và từng args_json ra khỏi JSON bao ngoài của Codex."""

    def __init__(self, req: ChatRequest):
        self.req = req
        self.raw = ""
        self.content = ""
        self.calls: dict[int, tuple[str, str]] = {}

    def _tool(self, index: int, name: str, args: str) -> dict | None:
        """C5 [3]: id, loại và tên chỉ xuất hiện ở mảnh đầu của mỗi hàm."""
        previous, sent = self.calls.get(index, (name, ""))
        if previous != name or self.content:
            raise BridgeError(502, "invalid_response", "Codex thay đổi lời gọi công cụ")
        delta = _suffix(sent, args)
        if index not in self.calls:
            call = {"index": index, "id": "call_" + uuid4().hex, "type": "function",
                    "function": {"name": name, "arguments": delta}}
        elif delta:
            call = {"index": index, "function": {"arguments": delta}}
        else:
            return None
        self.calls[index] = (name, args)
        return {"tool_calls": [call]}

    def _text(self, text: str) -> list[dict]:
        """C5 [3]: đối chiếu với nội dung đã chuyển cho client."""
        delta = _suffix(self.content, text)
        self.content = text
        return [{"content": delta}] if delta else []

    def feed(self, fragment: str) -> list[dict]:
        """C5 [3]: không chờ đóng chuỗi JSON mới chuyển tham số cho client."""
        if not self.req.names:
            self.content += fragment
            return [{"content": fragment}] if fragment else []
        self.raw += fragment
        try:
            partial = from_json(self.raw, allow_partial="trailing-strings")
        except ValueError:
            return []  # Có thể đang ở giữa escape, completion() sẽ kiểm JSON đầy đủ.
        calls = partial.get("calls") if isinstance(partial, dict) else None
        if not isinstance(calls, list):
            return []
        if (not calls and self.req.tool_choice == "auto" and not self.req.response_format.json_schema
                and isinstance(partial.get("text"), str)):
            return self._text(partial["text"])
        deltas = []
        for i, call in enumerate(calls):
            if not isinstance(call, dict) or call.get("name") not in self.req.names:
                continue
            args = call.get("args_json")
            if isinstance(args, str) and (delta := self._tool(i, call["name"], args)):
                deltas.append(delta)
        return deltas

    def finish(self, message: dict) -> list[dict]:
        """C5 [3]: bổ sung phần còn thiếu nếu CLI chỉ gửi một số delta hoặc chỉ gửi item/completed."""
        calls = message.get("tool_calls", [])
        if any(i >= len(calls) for i in self.calls):
            raise BridgeError(502, "invalid_response", "Codex thiếu lời gọi công cụ đã phát")
        if not calls:
            return self._text(message["content"])
        deltas = []
        for i, call in enumerate(calls):
            fn = call["function"]
            if delta := self._tool(i, fn["name"], fn["arguments"]):
                deltas.append(delta)
        return deltas


def _sse(data: dict) -> bytes:
    """C5 [3]: mỗi sự kiện JSON chiếm một dòng data và một dòng trống."""
    return ("data: " + json.dumps(data, ensure_ascii=False, separators=(",", ":")) + "\n\n").encode()


class ChatStream(StreamingResponse):
    """C5 [3]: chờ delta đầu tiên để lỗi sớm vẫn trả đúng HTTP status và Retry-After."""

    def __init__(self, pool: CodexPool, req: ChatRequest):
        super().__init__((), media_type="text/event-stream",
                         headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"})
        self.pool, self.req = pool, req

    async def stream_response(self, send: Send) -> None:
        """C5 [3]: ghi trực tiếp qua ASGI để client chậm không làm tích luỹ hàng đợi delta."""
        decoder = _Deltas(self.req)
        meta = {"id": "chatcmpl-" + uuid4().hex, "object": "chat.completion.chunk",
                "created": int(time.time()), "model": self.req.model}
        include_usage = self.req.stream_options and self.req.stream_options.include_usage
        started = False

        async def emit(delta: dict, reason: str | None = None) -> None:
            choice = {"index": 0, "delta": delta, "finish_reason": reason}
            chunk = {**meta, "choices": [choice]}
            if include_usage:
                chunk["usage"] = None
            await send({"type": "http.response.body", "body": _sse(chunk), "more_body": True})

        async def publish(deltas: list[dict]) -> None:
            nonlocal started
            if deltas and not started:
                await send({"type": "http.response.start", "status": 200, "headers": self.raw_headers})
                started = True
                await emit({"role": "assistant"})
            for delta in deltas:
                await emit(delta)

        async def on_delta(fragment: str) -> None:
            await publish(decoder.feed(fragment))

        try:
            result = await self.pool.chat(self.req, on_delta)
            choice = result["choices"][0]
            await publish(decoder.finish(choice["message"]))
            await emit({}, choice["finish_reason"])
            if include_usage:
                usage = {**meta, "choices": [], "usage": result["usage"]}
                await send({"type": "http.response.body", "body": _sse(usage), "more_body": True})
        except BridgeError as exc:
            if not started:
                raise
            await send({"type": "http.response.body", "body": _sse(exc.payload()), "more_body": True})
        await send({"type": "http.response.body", "body": b"data: [DONE]\n\n", "more_body": False})
