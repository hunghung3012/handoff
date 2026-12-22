"""C5 [2]: adapter JSONL dựa trên assistant/llm/codex_app_server.py."""

import asyncio
import json
import math
import os
import re
import shutil
import tempfile
import time
from collections.abc import Awaitable, Callable
from importlib.metadata import version
from pathlib import Path

from .config import Settings
from .images import ImageOutput, ImageRequest
from .openai_types import BridgeError, ChatRequest

_BLOCKED = {"commandExecution", "fileChange", "webSearch", "mcpToolCall", "dynamicToolCall",
            "imageGeneration", "imageView", "collabAgentToolCall"}
DeltaHandler = Callable[[str], Awaitable[None]]


def _retry_after(error: dict) -> int | None:
    """C5 [2]: chỉ trả số giây khi Codex cho biết thời gian chờ hoặc mốc đặt lại."""
    for info in (error, error.get("data"), error.get("headers")):
        if not isinstance(info, dict):
            continue
        for key in ("retryAfterSeconds", "retryAfter", "retry_after", "Retry-After", "retry-after", "resetsAt"):
            try:
                value = float(info[key])
                if key == "resetsAt":
                    value -= time.time()
                if value >= 0 and math.isfinite(value):
                    return math.ceil(value)
            except (KeyError, TypeError, ValueError, OverflowError):
                continue
    match = re.search(r"retry[- ]after[: ]+(\d{1,9})\b", str(error.get("message", "")), re.IGNORECASE)
    return int(match[1]) if match else None


def _failure(error: dict) -> BridgeError:
    """C5 [2]: phân loại lỗi RPC và lỗi lượt, không trả nguyên văn dữ liệu riêng của CLI."""
    data = error.get("data")
    data = data if isinstance(data, dict) else {}
    info = error.get("codexErrorInfo") or data.get("codexErrorInfo")
    code = next(iter(info), "") if isinstance(info, dict) else info
    detail = info.get(code) if isinstance(info, dict) else None
    status = detail.get("httpStatusCode") if isinstance(detail, dict) else error.get("code")
    msg = f"{error.get('message', '')} {data.get('message', '')}".lower()
    if (status == 429 or code in ("usageLimitExceeded", "sessionBudgetExceeded", "rateLimitExceeded")
            or str(code).endswith("SpendLimitExceeded") or any(s in msg for s in (
                "usage limit", "quota", "too many requests", "rate limit", "out of credits", "429"))):
        return BridgeError(429, "rate_limit_exceeded", "Codex đã hết hạn mức hoặc quá nhiều yêu cầu",
                           _retry_after(error))
    if status == 401 or code == "unauthorized" or any(s in msg for s in (
        "not logged in", "login required", "codex login", "sign in", "not signed in",
        "unauthorized", "not authenticated", "authentication", "401",
    )):
        return BridgeError(503, "codex_not_logged_in", "Codex chưa đăng nhập")
    if status in (408, 504) or code == "timeout" or "timeout" in msg or "timed out" in msg:
        return BridgeError(504, "timeout", "Codex quá thời gian chờ")
    if (status in (-32600, -32602, 400) or code in ("badRequest", "modelNotFound", "contextWindowExceeded")
            or "invalid request" in msg or "bad request" in msg):
        return BridgeError(400, "invalid_request", "Codex từ chối yêu cầu không hợp lệ")
    if code == "serverOverloaded" or status == 503:
        return BridgeError(503, "codex_unavailable", "Codex tạm thời không sẵn sàng")
    return BridgeError(502, "codex_error", "Codex không hoàn thành được yêu cầu")


def _usage(tokens: dict) -> dict:
    """C5 [2]: mỗi thread chỉ có một lượt, ưu tiên thống kê của lượt cuối."""
    counts = tokens.get("last") or tokens.get("total") or tokens
    prompt, completion = counts.get("inputTokens", 0), counts.get("outputTokens", 0)
    return {"prompt_tokens": prompt, "completion_tokens": completion,
            "total_tokens": counts.get("totalTokens", prompt + completion)}


class _Server:
    """C5 [2]: một tiến trình, mỗi lần chỉ nhận một lượt trong thư mục tạm riêng."""

    def __init__(self, settings: Settings):
        self.settings = settings
        self.proc: asyncio.subprocess.Process | None = None
        self.tmp: tempfile.TemporaryDirectory | None = None
        self.active: tuple[str, str] | None = None
        self.request_id = 0
        self.idle: asyncio.TimerHandle | None = None
        self.closing: asyncio.Task | None = None
        self.image_mode = False

    @property
    def running(self) -> bool:
        """C5 [2]: kiểm tra tiến trình hiện có, không khởi động CLI."""
        return self.proc is not None and self.proc.returncode is None

    async def _connect(self, image_mode: bool) -> None:
        """C5 [4]: chỉ dùng lại CLI giữa các lượt chat, không dùng chung thư mục với lượt ảnh."""
        if self.running and not image_mode and not self.image_mode:
            return
        await self.close()
        self.image_mode = image_mode
        self.tmp = tempfile.TemporaryDirectory(prefix="handoff-bridge-")
        binary = self.settings.codex_bin
        env = {k: v for k, v in os.environ.items() if k.upper() != "INTERNAL_KEY"}
        if image_mode:
            env["CODEX_HOME"] = str(self.settings.codex_home.expanduser().resolve())
        self.proc = await asyncio.create_subprocess_exec(
            shutil.which(binary) or binary, "app-server", cwd=self.tmp.name, env=env,
            stdin=asyncio.subprocess.PIPE, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL,
            limit=16 * 1024 * 1024,
        )
        await self._call("initialize", {
            "clientInfo": {"name": "handoff_ai_bridge", "title": "Handoff AI bridge",
                           "version": version("handoff-ai-bridge")},
            "capabilities": None,
        })
        await self._send({"method": "initialized"})

    async def _send(self, message: dict) -> None:
        """C5 [2]: ghi đúng một dòng UTF-8 và chờ pipe nhận dữ liệu."""
        self.proc.stdin.write((json.dumps(message, ensure_ascii=False) + "\n").encode())
        await self.proc.stdin.drain()

    async def _receive(self) -> dict:
        """C5 [4]: chỉ lượt ảnh được dùng imageGeneration và lưu kết quả trong sandbox."""
        line = await self.proc.stdout.readline()
        if not line:
            raise BridgeError(502, "codex_stopped", "Tiến trình Codex đã dừng")
        msg = json.loads(line)
        method, params = msg.get("method"), msg.get("params") or {}
        if method and "id" in msg:
            if params.get("threadId") and params.get("turnId"):
                self.active = (params["threadId"], params["turnId"])
            await self._send({"id": msg["id"], "error": {"code": -32601, "message": "Không cho phép"}})
            raise BridgeError(502, "unexpected_tool", "Codex yêu cầu quyền ngoài phạm vi chat")
        if method == "turn/started":
            self.active = (params["threadId"], params["turn"]["id"])
        if method == "item/started":
            kind = params["item"]["type"]
            if kind in _BLOCKED and not (self.image_mode and kind == "imageGeneration"):
                self.active = (params["threadId"], params["turnId"])
                raise BridgeError(502, "unexpected_tool", "Đã chặn công cụ của Codex")
        if msg.get("error"):
            raise _failure(msg["error"])
        if method == "error" and not params.get("willRetry"):
            raise _failure(params["error"])
        return msg

    async def _call(self, method: str, params: dict, events: list | None = None) -> dict:
        """C5 [3]: giữ cả delta đến trước phản hồi RPC turn/start."""
        self.request_id += 1
        await self._send({"id": self.request_id, "method": method, "params": params})
        while True:
            msg = await self._receive()
            if msg.get("id") == self.request_id:
                return msg["result"]
            if events is not None and msg.get("method") in (
                "item/started", "item/agentMessage/delta", "item/completed",
                "thread/tokenUsage/updated", "turn/completed",
            ):
                events.append(msg)

    async def turn(self, req: ChatRequest | ImageRequest, on_delta: DeltaHandler | None) -> dict:
        """C5 [4]: theo dõi đầu ra ảnh từ trước turn/start, chỉ nhận sự kiện đúng thread và lượt."""
        await self._connect(isinstance(req, ImageRequest))
        if isinstance(req, ImageRequest):
            instructions, inputs = req.inputs()
            model, effort, schema = self.settings.ai_bridge_model, "low", None
            policy = {"type": "workspaceWrite", "writableRoots": [self.tmp.name], "networkAccess": False,
                      "excludeTmpdirEnvVar": True, "excludeSlashTmp": True}
        else:
            instructions, inputs = req.prompt()
            model, effort, schema = req.model, req.reasoning_effort, req.output_schema()
            policy = {"type": "readOnly", "networkAccess": False}
        result = await self._call("thread/start", {
            "model": model, "cwd": self.tmp.name, "approvalPolicy": "never",
            "sandbox": "workspace-write" if self.image_mode else "read-only",
            "ephemeral": self.image_mode, "developerInstructions": instructions,
        })
        thread = result["thread"]["id"]
        params = {
            "threadId": thread, "model": model, "effort": effort, "input": inputs,
            "approvalPolicy": "never", "sandboxPolicy": policy,
        }
        if schema is not None:
            params["outputSchema"] = schema
        events = []
        output = ImageOutput(self.settings.codex_home, thread, Path(self.tmp.name)) if self.image_mode else None
        result = await self._call("turn/start", params, events)
        turn = result["turn"]["id"]
        self.active = (thread, turn)
        text, tokens = "", {}
        commentary = set()
        pending = iter(events)
        while True:
            msg = next(pending, None) or await self._receive()
            method, p = msg.get("method"), msg.get("params") or {}
            if p.get("threadId") != thread or p.get("turnId", turn) != turn:
                continue
            if output and method in ("item/started", "item/completed"):
                output.observe(p["item"])
            if method == "item/started" and p["item"].get("phase") == "commentary":
                commentary.add(p["item"]["id"])
            elif method == "item/agentMessage/delta" and on_delta and p.get("itemId") not in commentary:
                await on_delta(p["delta"])
            elif method == "item/completed" and p["item"]["type"] == "agentMessage":
                item = p["item"]
                if item.get("phase") != "commentary" and item.get("id") not in commentary:
                    text = item["text"]
            elif method == "thread/tokenUsage/updated":
                tokens = p["tokenUsage"]
            elif method == "turn/completed" and p["turn"]["id"] == turn:
                self.active = None
                if p["turn"].get("error"):
                    raise _failure(p["turn"]["error"])
                if p["turn"]["status"] != "completed":
                    raise BridgeError(502, "interrupted", "Lượt Codex bị gián đoạn")
                if output:
                    for item in p["turn"].get("items") or []:
                        output.observe(item)
                break
        await self._call("thread/unsubscribe", {"threadId": thread})
        if output:
            return await output.result()
        return req.completion(text, _usage(tokens))

    def start_close(self) -> None:
        """C5 [2]: giữ task dọn tiến trình để lượt mới chờ được."""
        self.closing = asyncio.create_task(self.close())

    async def close(self) -> None:
        """C5 [2]: báo ngắt lượt rồi đóng pipe, thu hồi cả tiến trình không phản hồi."""
        if self.idle:
            self.idle.cancel()
            self.idle = None
        try:
            if self.running:
                try:
                    async with asyncio.timeout(1):
                        if self.active:
                            thread, turn = self.active
                            await self._send({"id": self.request_id + 1, "method": "turn/interrupt",
                                              "params": {"threadId": thread, "turnId": turn}})
                        self.proc.stdin.close()
                        await self.proc.communicate()
                except (OSError, TimeoutError):
                    if self.running:
                        self.proc.kill()
                    await self.proc.communicate()
        finally:
            self.active = self.proc = None
            if self.tmp:
                self.tmp.cleanup()
                self.tmp = None


class CodexPool:
    """C5 [2]: hàng đợi chung, ưu tiên dùng lại tiến trình vừa phục vụ lượt trước."""

    def __init__(self, settings: Settings):
        self.settings = settings
        self.servers = [_Server(settings) for _ in range(settings.ai_bridge_concurrency)]
        self.available = asyncio.LifoQueue()
        for server in self.servers:
            self.available.put_nowait(server)
        self.waiting = 0

    def health(self) -> dict:
        """C5 [2]: queue chỉ đếm yêu cầu chưa được cấp tiến trình."""
        return {"status": "ok", "running": any(s.running for s in self.servers), "queue": self.waiting}

    async def chat(self, req: ChatRequest, on_delta: DeltaHandler | None = None) -> dict:
        """C5 [4]: giữ hạn chờ chat cho cả JSON và SSE."""
        return await self._run(req, self.settings.ai_bridge_timeout_s, on_delta)

    async def image(self, req: ImageRequest) -> dict:
        """C5 [4]: dùng hạn chờ ảnh riêng, tính cả thời gian xếp hàng."""
        return await self._run(req, self.settings.ai_bridge_image_timeout_s, None)

    async def _run(self, req: ChatRequest | ImageRequest, timeout: float, on_delta: DeltaHandler | None) -> dict:
        """C5 [4]: dùng chung giới hạn tiến trình, chỉ giữ lại tiến trình chat thành công."""
        server = None
        success = False
        try:
            async with asyncio.timeout(timeout):
                self.waiting += 1
                try:
                    server = await self.available.get()
                finally:
                    self.waiting -= 1
                if server.idle:
                    server.idle.cancel()
                if server.closing:
                    await asyncio.shield(server.closing)
                    server.closing = None
                result = await server.turn(req, on_delta)
                success = True
                return result
        except TimeoutError:
            raise BridgeError(504, "timeout", "Quá thời gian chờ Codex") from None
        except FileNotFoundError:
            raise BridgeError(503, "codex_unavailable", "Không tìm thấy Codex CLI") from None
        except OSError:
            raise BridgeError(502, "codex_io_error", "Không kết nối được với Codex CLI") from None
        except (ValueError, TypeError, KeyError, AttributeError, RecursionError):
            raise BridgeError(502, "invalid_response", "Phản hồi app-server không hợp lệ") from None
        finally:
            if server is not None:
                try:
                    if success and not isinstance(req, ImageRequest):
                        server.idle = asyncio.get_running_loop().call_later(
                            self.settings.ai_bridge_idle_s, server.start_close)
                    elif not server.closing:
                        # Client ngắt SSE có thể huỷ cả task đang gửi. Lượt sau phải chờ dọn xong.
                        server.start_close()
                        await asyncio.shield(server.closing)
                finally:
                    self.available.put_nowait(server)

    async def close(self) -> None:
        """C5 [2]: giải phóng tất cả slot khi FastAPI dừng."""
        for server in self.servers:
            if server.closing:
                await server.closing
            else:
                await server.close()
