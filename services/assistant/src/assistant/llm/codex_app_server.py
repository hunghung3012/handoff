"""C5 [3]: gọi Codex app-server qua JSONL, chỉ nhận đề xuất gọi công cụ của trợ lý."""

from __future__ import annotations

import atexit
import json
import shutil
import subprocess
import tempfile
import threading
import time
from collections import deque
from collections.abc import Callable
from importlib.metadata import version
from pathlib import Path
from queue import Empty, Queue

from pydantic_core import from_json

from .base import Completion, LLMError, LLMProvider, Message, StreamEvent, ToolCall, ToolSpec, short_request

_BLOCKED = {"commandExecution", "fileChange", "webSearch", "mcpToolCall", "dynamicToolCall"}
_RULES = (
    "Chỉ trả JSON đúng outputSchema. Không chạy lệnh, không đọc hoặc sửa file, không truy cập web, "
    "không dùng công cụ của Codex. Đề xuất công cụ của trợ lý qua calls, mỗi args_json là chuỗi "
    "JSON mã hoá một object tham số. Chỉ chọn tên trong enum của lượt hiện tại."
)


def _schema(names: list[str], require_tool: bool) -> dict:
    """C5 [3]: schema nghiêm ngặt, trường tuỳ chọn nhận null."""
    props = {}
    if names:
        props["calls"] = {
            "type": "array", "minItems": int(require_tool),
            "items": {
                "type": "object", "additionalProperties": False, "required": ["name", "args_json"],
                "properties": {
                    "name": {"type": "string", "enum": names},
                    "args_json": {"type": "string"},
                },
            },
        }
    elif require_tool:
        raise LLMError("Codex cần ít nhất một công cụ")
    if not require_tool:
        props["text"] = {"type": ["string", "null"] if names else "string"}
    return {"type": "object", "additionalProperties": False, "required": list(props), "properties": props}


def _inputs(messages: list[Message]) -> list[dict]:
    """C5 [3]: dựng lịch sử trung lập, giữ ảnh cạnh tin nhắn gốc."""
    inputs = []
    for m in messages:
        lines = []
        if m.text:
            label = "Người dùng" if m.role == "user" else "Trợ lý"
            lines.append(f"{label}: {m.text}")
        for call in m.tool_calls:
            lines.append(f"Trợ lý: gọi {call.name} {json.dumps(call.args, ensure_ascii=False)}")
        for result in m.tool_results:
            lines.append(f"Kết quả công cụ {result.call.name}: {json.dumps(result.content, ensure_ascii=False)}")
        if lines:
            inputs.append({"type": "text", "text": "\n".join(lines), "text_elements": []})
        inputs.extend({"type": "image", "url": f"data:{i.mime};base64,{i.data_b64}"} for i in m.images)
    return inputs


def _failure(error: dict, model: str) -> LLMError:
    """C5 [3]: chỉ trả thông báo cố định, không đưa lỗi gốc chứa dữ liệu riêng vào log."""
    detail = error.get("data")
    if not isinstance(detail, dict):
        detail = {}
    info = error.get("codexErrorInfo") or detail.get("codexErrorInfo")
    code = next(iter(info), "") if isinstance(info, dict) else str(info)
    msg = f"{error.get('message', '')} {detail.get('message', '')}".lower()
    if code == "unauthorized" or any(s in msg for s in (
        "unauthorized", "not logged in", "login required", "codex login", "sign in", "not signed in",
        "401", "authentication", "not authenticated", "invalid api key",
    )):
        return LLMError("Codex chưa đăng nhập ChatGPT")
    if code == "modelNotFound" or ("model" in msg and any(s in msg for s in (
        "not supported", "not found", "not available", "does not exist",
    ))):
        return LLMError(f"Codex: model {model} không dùng được với tài khoản ChatGPT")
    if code in ("usageLimitExceeded", "sessionBudgetExceeded") or code.endswith("SpendLimitExceeded") or any(
        s in msg for s in ("usage limit", "quota", "out of credits", "spend limit")
    ):
        return LLMError("Codex hết hạn mức ChatGPT")
    if code == "rateLimitExceeded" or "rate limit" in msg or "429" in msg or "too many requests" in msg:
        return LLMError("Codex nhận quá nhiều yêu cầu, hãy thử lại sau", retryable=True)
    if code == "contextWindowExceeded":
        return LLMError("Lịch sử hội thoại quá dài cho Codex")
    temporary = code in {
        "serverOverloaded", "internalServerError", "httpConnectionFailed", "responseStreamConnectionFailed",
        "responseStreamDisconnected", "responseTooManyFailedAttempts", "flexUnavailable", "policyCapacityUnavailable",
    } or any(s in msg for s in (
        "timeout", "timed out", "temporarily", "overloaded", "connection", "try again", "502", "503", "504",
    ))
    return LLMError("Codex không hoàn thành được yêu cầu", retryable=temporary)


class _Server:
    """C5 [3]: một phiên JSONL. Mỗi tiến trình có hàng đợi và danh sách thread riêng."""

    def __init__(self, binary: str, cwd: str, model: str):
        self.model = model
        self.cwd = cwd
        self.proc = subprocess.Popen(
            [shutil.which(binary) or binary, "app-server"], cwd=cwd,
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
            text=True, encoding="utf-8", bufsize=1,
        )
        self.inbox: Queue[dict | LLMError | None] = Queue()
        self.pending: deque[dict] = deque()
        self.last_turn: dict[str, str] = {}
        self.request_id = 0
        self.active: tuple[str, str] | None = None
        threading.Thread(target=self._read, name="codex-stdout", daemon=True).start()

    def _read(self) -> None:
        """C5 [3]: báo EOF ngay cả khi CLI chết hoặc trả JSONL sai."""
        try:
            with self.proc.stdout as stdout:
                for line in stdout:
                    msg = json.loads(line)
                    if not isinstance(msg, dict):
                        raise TypeError
                    self.inbox.put(msg)
        except (TypeError, ValueError, OSError, RecursionError):
            self.inbox.put(LLMError("Không đọc được JSONL từ Codex", retryable=True))
        finally:
            self.inbox.put(None)

    def send(self, msg: dict) -> None:
        self.proc.stdin.write(json.dumps(msg, ensure_ascii=False) + "\n")
        self.proc.stdin.flush()

    def receive(self, deadline: float) -> dict:
        """C5 [3]: áp dụng hạn chung, từ chối yêu cầu ngược cả lúc đang chờ phản hồi RPC."""
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise TimeoutError
        try:
            msg = self.inbox.get(timeout=remaining)
        except Empty:
            raise TimeoutError from None
        if msg is None:
            self.active = None  # stdout đã đóng, không gửi interrupt vào pipe đã mất đầu đọc
            raise LLMError("Tiến trình Codex đã dừng", retryable=True)
        if isinstance(msg, LLMError):
            raise msg
        method = msg.get("method")
        params = msg.get("params") or {}
        if "method" in msg and "id" in msg:
            self.send({"id": msg["id"], "error": {"code": -32601, "message": "Không cho phép"}})
            if isinstance(params, dict) and params.get("threadId") and params.get("turnId"):
                self.active = (params["threadId"], params["turnId"])
            raise LLMError("Codex định chạy lệnh, đã chặn")
        if method == "turn/started":
            self.active = (params["threadId"], params["turn"]["id"])
        if method == "thread/closed":
            self.last_turn.pop(params["threadId"], None)
        if method == "item/started" and params["item"]["type"] in _BLOCKED:
            self.active = (params["threadId"], params["turnId"])
            raise LLMError("Codex định chạy lệnh, đã chặn")
        if msg.get("error"):
            raise _failure(msg["error"], self.model)
        if method == "error" and not params.get("willRetry"):
            raise _failure(params["error"], self.model)
        return msg

    def call(self, method: str, params: dict, deadline: float) -> dict:
        """C5 [3]: giữ các sự kiện đến trước phản hồi turn/start."""
        self.request_id += 1
        self.send({"id": self.request_id, "method": method, "params": params})
        while True:
            msg = self.receive(deadline)
            if msg.get("id") == self.request_id:
                return msg["result"]
            if method == "turn/start" and msg.get("method") in (
                "item/agentMessage/delta", "item/completed", "turn/completed",
            ):
                self.pending.append(msg)

    def close(self) -> None:
        """C5 [3]: ngắt lượt chưa kết thúc rồi đóng stdin để CLI thoát."""
        try:
            with self.proc.stdin:
                if self.active and self.proc.poll() is None:
                    thread, turn = self.active
                    self.send({"id": self.request_id + 1, "method": "turn/interrupt",
                               "params": {"threadId": thread, "turnId": turn}})
            self.proc.wait(timeout=1)
        except (OSError, subprocess.TimeoutExpired):
            # Windows có thể báo EINVAL khi CLI chết giữa poll và flush. Thu hồi tiến trình
            # thay vì để lỗi đóng pipe che mất lý do ngắt lượt.
            self.proc.kill()
            self.proc.wait()


def _stream_reply(buf: str, sent: dict[int, str], emit: Callable[[StreamEvent], None]) -> None:
    """C5 [3]: chỉ chuyển phần tham số reply vừa đọc thêm sang ReplyWatcher."""
    try:
        obj = from_json(buf, allow_partial="trailing-strings")
    except ValueError:
        return  # delta có thể cắt giữa escape JSON
    calls = obj.get("calls") if isinstance(obj, dict) else None
    if not isinstance(calls, list):
        return
    for i, call in enumerate(calls):
        if not isinstance(call, dict) or call.get("name") != "reply":
            continue
        args = call.get("args_json")
        old = sent.get(i, "")
        if isinstance(args, str) and args.startswith(old) and len(args) > len(old):
            emit(StreamEvent("tool_args", args[len(old):], tool_index=i, tool_name="reply"))
            sent[i] = args


def _parse(text: str, names: list[str], required: bool, turn: str) -> tuple[str | None, list[ToolCall]]:
    """C5 [3]: kiểm tra cả JSON ngoài và từng object tham số trước khi giao cho agent."""
    try:
        obj = json.loads(text)
        if not isinstance(obj, dict) or obj.keys() - ({"calls"} if required else {"calls", "text"}):
            raise ValueError
        calls = obj.get("calls", [])
        content = obj.get("text")
        if not isinstance(calls, list) or (not calls and (required or not content)):
            raise ValueError
        if content is not None and not isinstance(content, str):
            raise ValueError
        tools = []
        for i, call in enumerate(calls):
            if not isinstance(call, dict) or set(call) != {"name", "args_json"} or call["name"] not in names:
                raise ValueError
            args = json.loads(call["args_json"])
            if not isinstance(args, dict):
                raise TypeError
            tools.append(ToolCall(call["name"], args, id=f"codex_{turn}_{i}"))
        return content, tools
    except (ValueError, TypeError, RecursionError):
        raise LLMError("Codex trả JSON hoặc tham số công cụ không hợp lệ", retryable=True) from None


class CodexAppServerProvider(LLMProvider):
    """C5 [3]: dùng chung một app-server, tuần tự hoá cả lượt và tách lịch sử theo thread."""

    name = "codex"

    def __init__(self, bin: str = "codex", model: str = "gpt-6.3-astra", effort: str = "low",
                 timeout_s: float = 120, workdir: str | Path | None = None):
        self.bin, self.model, self.effort, self.timeout_s = bin, model, effort, timeout_s
        self._workdir = workdir
        self._tmp: tempfile.TemporaryDirectory | None = None
        self._server: _Server | None = None
        self._lock = threading.Lock()

    def _connect(self, deadline: float) -> _Server:
        """C5 [3]: tạo thư mục trống riêng, bắt tay một lần cho mỗi tiến trình."""
        if self._server and self._server.proc.poll() is None:
            # Chỉ luồng giữ lock đọc hàng đợi. Xử lý thread/closed đến giữa hai lượt trước khi nối tiếp.
            while not self._server.inbox.empty():
                self._server.receive(deadline)
            return self._server
        self._disconnect()
        self._tmp = tempfile.TemporaryDirectory(prefix="handoff-codex-", dir=self._workdir)
        atexit.register(self.close)
        server = self._server = _Server(self.bin, self._tmp.name, self.model)
        server.call("initialize", {
            "clientInfo": {"name": "handoff_assistant", "title": "Handoff assistant",
                           "version": version("handoff-assistant")},
            "capabilities": None,
        }, deadline)
        server.send({"method": "initialized"})
        return server

    def _disconnect(self) -> None:
        server, self._server = self._server, None
        try:
            if server:
                server.close()
        finally:
            if self._tmp:
                self._tmp.cleanup()
                self._tmp = None
                atexit.unregister(self.close)

    def close(self) -> None:
        """C5 [3]: giải phóng tiến trình và thư mục tạm khi service dừng."""
        with self._lock:
            self._disconnect()

    def generate(self, system, messages, tools, *, require_tool=True) -> Completion:
        return self.generate_stream(system, messages, tools, require_tool=require_tool, on_event=None)

    def generate_stream(self, system: str, messages: list[Message], tools: list[ToolSpec], *,
                        require_tool: bool = True, on_event: Callable[[StreamEvent], None] | None) -> Completion:
        """C5 [3]: mỗi lượt có một hạn chung, lỗi giữa lượt thì loại bỏ phiên đang dở."""
        names = [tool.name for tool in tools]
        schema = _schema(names, require_tool)
        with self._lock:
            deadline = time.monotonic() + self.timeout_s
            completed = False
            try:
                server = self._connect(deadline)
                thread, new_messages = self._thread(server, system, messages, tools, deadline)
                result = server.call("turn/start", {
                    "threadId": thread, "input": _inputs(new_messages), "model": self.model,
                    "effort": "low" if short_request(tools) else self.effort,
                    "outputSchema": schema, "approvalPolicy": "never",
                    "sandboxPolicy": {"type": "readOnly", "networkAccess": False},
                }, deadline)
                turn = result["turn"]["id"]
                server.active = (thread, turn)
                text = self._collect(server, thread, turn, deadline, on_event)
                content, calls = _parse(text, names, require_tool, turn)
                server.last_turn[thread] = turn
                completed = True
                return Completion(content, calls, raw={"thread_id": thread, "turn_id": turn},
                                  provider=self.name, model=self.model)
            except TimeoutError:
                raise LLMError("Codex quá thời gian chờ", retryable=True) from None
            except FileNotFoundError:
                raise LLMError("Không tìm thấy Codex hoặc thư mục làm việc") from None
            except OSError:
                raise LLMError("Không thể kết nối tiến trình Codex", retryable=True) from None
            except (KeyError, TypeError, ValueError, AttributeError):
                raise LLMError("Phản hồi app-server không hợp lệ", retryable=True) from None
            finally:
                if not completed:
                    self._disconnect()

    def _thread(self, server: _Server, system: str, messages: list[Message], tools: list[ToolSpec],
                deadline: float) -> tuple[str, list[Message]]:
        """C5 [3]: chỉ nối tiếp lượt gần nhất của thread còn sống trong phiên này."""
        for i in range(len(messages) - 1, -1, -1):
            m = messages[i]
            if m.role != "assistant":
                continue
            if m.raw_provider == self.name and isinstance(m.raw, dict):
                tid = m.raw.get("thread_id")
                latest = server.last_turn.get(tid) if isinstance(tid, str) else None
                if latest and m.raw.get("turn_id", latest) == latest:
                    return tid, messages[i + 1:]
            break

        specs = [{"name": t.name, "description": t.description, "parameters": t.parameters} for t in tools]
        instructions = f"{system}\nCông cụ của trợ lý: {json.dumps(specs, ensure_ascii=False)}\n{_RULES}"
        result = server.call("thread/start", {
            "model": self.model, "cwd": server.cwd, "approvalPolicy": "never", "sandbox": "read-only",
            "ephemeral": False, "developerInstructions": instructions,
        }, deadline)
        return result["thread"]["id"], messages

    def _collect(self, server: _Server, thread: str, turn: str, deadline: float,
                 emit: Callable[[StreamEvent], None] | None) -> str:
        """C5 [3]: phát delta của reply, chỉ chốt kết quả sau turn/completed."""
        text = ""
        buffers: dict[str, str] = {}
        sent: dict[int, str] = {}
        while True:
            msg = server.pending.popleft() if server.pending else server.receive(deadline)
            method = msg.get("method")
            p = msg.get("params") or {}
            if not isinstance(p, dict) or p.get("threadId") != thread or p.get("turnId", turn) != turn:
                continue
            if method == "item/agentMessage/delta" and emit:
                key = p["itemId"]
                buffers[key] = buffers.get(key, "") + p["delta"]
                _stream_reply(buffers[key], sent, emit)
            elif method == "item/completed" and p["item"]["type"] == "agentMessage":
                text = p["item"]["text"]
            elif method == "turn/completed" and p["turn"]["id"] == turn:
                server.active = None
                result = p["turn"]
                if result.get("error"):
                    raise _failure(result["error"], self.model)
                if result["status"] != "completed":
                    raise LLMError("Lượt Codex bị gián đoạn", retryable=True)
                return text
