"""C5 [2]: nhà cung cấp kiểu OpenAI Chat Completions (REST qua httpx, không dùng SDK `openai`).

C5 [1]: Cockpit và bridge hỗ trợ `tool_choice="required"`. Gateway giữ `auto` và nhắc tối đa
một lần khi cần công cụ (ADR-0016).
"""

from __future__ import annotations

import json
import logging
import time
from collections.abc import Callable
from typing import Any

import httpx

from .base import (
    SHORT_OUTPUT_TOKENS,
    Completion,
    LLMError,
    LLMProvider,
    Message,
    StreamEvent,
    ToolCall,
    ToolSpec,
    short_request,
)
from .schema import clean_schema

log = logging.getLogger(__name__)

RETRY_STATUS = {429, 500, 502, 503, 504, 524}
UNAVAILABLE_STATUS = {503, 524}
NUDGE = "[Hệ thống] Không trả lời bằng chữ. Gọi đúng 1 công cụ trong danh sách (câu trả lời cuối dùng công cụ reply)."


class OpenAICompatProvider(LLMProvider):
    """C5 [1]: gọi Chat Completions theo khả năng ép gọi công cụ và số lần thử lại của từng cổng."""

    def __init__(self, *, name: str, api_key: str, base_url: str, model: str, timeout_s: float = 90.0,
                 reasoning_effort: str | None = None, temperature: float | None = 0.3,
                 env_prefix: str = "LLM_GATEWAY", client: httpx.Client | None = None,
                 tool_choice_required: bool = False, max_retries: int = 2, api_key_env: str | None = None):
        """C5 [1]: đặt max_retries=0 để chuyển dự phòng ngay khi cổng chính lỗi."""
        self._api_key_env = api_key_env or f"{env_prefix}_API_KEY"
        if not api_key:
            raise LLMError(f"Chưa cấu hình {self._api_key_env} (đặt trong .secrets/local.env)")
        if not base_url:
            raise LLMError(f"Chưa cấu hình {env_prefix}_BASE_URL (đặt trong .secrets/local.env)")
        self.name = name
        self.model = model
        self._model_env = "LLM_MODEL" if env_prefix == "LLM_GATEWAY" else f"{env_prefix}_MODEL"
        self._tool_choice_required = tool_choice_required
        self._max_retries = max_retries
        self._url = base_url.rstrip("/") + "/chat/completions"
        self._key = api_key
        self._reasoning_effort = reasoning_effort
        self._temperature = temperature
        self._client = client or httpx.Client(timeout=timeout_s)

    def _messages(self, system: str, messages: list[Message]) -> list[dict]:
        """C5 [2]: dựng lại tin nhắn khi raw thuộc nhà cung cấp khác."""
        out: list[dict] = [{"role": "system", "content": system}]
        for m in messages:
            if m.role == "tool":
                out += [{"role": "tool", "tool_call_id": r.call.id,
                         "content": json.dumps(r.content, ensure_ascii=False)} for r in m.tool_results]
            elif m.role == "assistant":
                if m.raw is not None and m.raw_provider in (None, self.name):
                    out.append(m.raw)  # nguyên văn: giữ reasoning_content + tool_calls (thinking cần gửi lại)
                    continue
                msg: dict[str, Any] = {"role": "assistant", "content": m.text}
                if m.tool_calls:
                    msg["tool_calls"] = [{"id": c.id, "type": "function", "function": {
                        "name": c.name, "arguments": json.dumps(c.args, ensure_ascii=False)}} for c in m.tool_calls]
                out.append(msg)
            elif m.images:
                parts: list[dict] = [{"type": "text", "text": m.text}] if m.text else []
                parts += [{"type": "image_url", "image_url": {"url": f"data:{i.mime};base64,{i.data_b64}"}}
                          for i in m.images]
                out.append({"role": "user", "content": parts})
            else:
                out.append({"role": "user", "content": m.text or ""})
        return out

    def _body(self, msgs: list[dict], tools: list[ToolSpec], require_tool: bool) -> dict:
        """C5 [1]: chỉ ép gọi công cụ khi có công cụ, agent yêu cầu và cổng hỗ trợ."""
        body: dict[str, Any] = {"model": self.model, "messages": msgs, "stream": False}
        if tools:
            body["tools"] = [{"type": "function", "function": {
                "name": t.name, "description": t.description, "parameters": clean_schema(t.parameters),
                # strict chỉ gửi cho Cockpit / bridge (cờ tool_choice_required); cổng DeepSeek dự phòng có thể từ chối trường lạ.
                **({"strict": True} if t.strict and self._tool_choice_required else {}),
            }} for t in tools]
            body["tool_choice"] = "required" if require_tool and self._tool_choice_required else "auto"
        if self._reasoning_effort is not None:
            body["reasoning_effort"] = self._reasoning_effort
        if self._temperature is not None:
            body["temperature"] = self._temperature
        if short_request(tools):
            body.update(reasoning_effort="low", max_tokens=SHORT_OUTPUT_TOKENS)
        return body

    def generate(self, system: str, messages: list[Message], tools: list[ToolSpec], *,
                 require_tool: bool = True) -> Completion:
        """C5 [1]: gọi không stream với cùng lựa chọn công cụ như khi stream."""
        return self._generate(system, messages, tools, require_tool, None)

    def generate_stream(self, system: str, messages: list[Message], tools: list[ToolSpec], *,
                        require_tool: bool = True, on_event: Callable[[StreamEvent], None]) -> Completion:
        """C5 [1]: sinh phát từng mẩu qua SSE; gọi on_event với từng StreamEvent.

        Lỗi HTTP trước byte đầu → thử lại như _post; đứt giữa chừng → LLMError(retryable=True), không thử lại
        (đã phát sự kiện cho người dùng). Kết quả Completion giống hệt generate() với cùng dữ liệu.
        """
        return self._generate(system, messages, tools, require_tool, on_event)

    def _generate(self, system: str, messages: list[Message], tools: list[ToolSpec], require_tool: bool,
                  on_event: Callable[[StreamEvent], None] | None) -> Completion:
        """C5 [1]: dùng cùng quy tắc nhắc gọi công cụ cho JSON và SSE."""
        def send(msgs: list[dict]) -> Completion:
            body = self._body(msgs, tools, require_tool)
            if on_event is None:
                return self._parse(self._post(body))
            body.update(stream=True, stream_options={"include_usage": True})
            return self._parse(self._post_stream(body, on_event))

        msgs = self._messages(system, messages)
        c = send(msgs)
        if self._tool_choice_required or not require_tool or not tools or c.tool_calls or short_request(tools):
            return c
        log.info("%s: model trả chữ không gọi công cụ, nhắc gọi công cụ 1 lần", self.name)
        again = send([*msgs, c.raw, {"role": "user", "content": NUDGE}])
        again.usage = _sum_usage(c.usage, again.usage)
        return again

    def _post_stream(self, body: dict, on_event: Callable[[StreamEvent], None]) -> dict:
        """C5 [1]: gửi body stream=True, đọc SSE, phát StreamEvent, trả raw response dict cho _parse.

        - delta.content → phát "text"; delta.reasoning_content → phát "thinking";
        - delta.tool_calls[i] → gom theo index, phát "tool_args" mỗi khi có arguments mới.
        """
        # Thử lại trước byte đầu (lỗi mạng / 5xx), không thử lại sau khi đã bắt đầu phát.
        delay = 2.0
        for attempt in range(self._max_retries + 1):
            try:
                with self._client.stream(
                    "POST", self._url,
                    json=body,
                    headers={"Authorization": f"Bearer {self._key}"},
                ) as resp:
                    if resp.status_code in RETRY_STATUS and attempt < self._max_retries:
                        # Đọc hết body rồi mới retry để httpx không giữ kết nối.
                        resp.read()
                        time.sleep(delay)
                        delay *= 2
                        continue
                    if resp.status_code >= 400:
                        resp.read()
                        raise self._http_error(httpx.Response(resp.status_code, content=resp.content,
                                                               headers=resp.headers))
                    return self._read_sse(resp, on_event)
            except httpx.HTTPError as e:
                if attempt == self._max_retries:
                    raise LLMError(f"Không gọi được {self.name}: {type(e).__name__}", retryable=True) from e
                time.sleep(delay)
                delay *= 2
        raise LLMError(f"{self.name} quá tải, thử lại sau", retryable=True)

    def _read_sse(self, resp: httpx.Response, on_event: Callable[[StreamEvent], None]) -> dict:
        """C5 [1]: đọc từng dòng SSE, gom tool_calls, phát StreamEvent, trả dict cho _parse."""
        text_buf = ""
        thinking_buf = ""
        # Mỗi tool call gom theo index: (id, name, arguments_so_far)
        tool_bufs: dict[int, dict[str, Any]] = {}
        usage: dict = {}
        finish_reason = "stop"

        try:
            for line in resp.iter_lines():
                if not line.startswith("data:"):
                    continue
                data = line[5:].strip()
                if data == "[DONE]":
                    break
                try:
                    chunk = json.loads(data)
                except json.JSONDecodeError:
                    continue

                # Lấy usage từ chunk cuối (stream_options include_usage).
                if chunk.get("usage"):
                    usage = chunk["usage"]

                choices = chunk.get("choices") or []
                if not choices:
                    continue
                if choices[0].get("finish_reason"):
                    finish_reason = choices[0]["finish_reason"]
                delta = choices[0].get("delta") or {}

                # Chữ thường (message).
                content = delta.get("content") or ""
                if content:
                    text_buf += content
                    on_event(StreamEvent(kind="text", delta=content))

                # Suy nghĩ (reasoning_content).
                reasoning = delta.get("reasoning_content") or ""
                if reasoning:
                    thinking_buf += reasoning
                    on_event(StreamEvent(kind="thinking", delta=reasoning))

                # Tham số công cụ (tool_calls dần từng mảnh).
                for tc in delta.get("tool_calls") or []:
                    idx = tc.get("index", 0)
                    if idx not in tool_bufs:
                        tool_bufs[idx] = {"id": "", "name": "", "arguments": ""}
                    buf = tool_bufs[idx]
                    if tc.get("id"):
                        buf["id"] = tc["id"]
                    fn = tc.get("function") or {}
                    if fn.get("name"):
                        buf["name"] = fn["name"]
                    args_delta = fn.get("arguments") or ""
                    if args_delta:
                        buf["arguments"] += args_delta
                        on_event(StreamEvent(kind="tool_args", delta=args_delta,
                                             tool_index=idx, tool_name=buf["name"] or None))
        except httpx.HTTPError as e:  # đứt / quá hạn giữa chừng: không thử lại (đã phát sự kiện)
            raise LLMError(f"{self.name} đứt kết nối giữa stream: {type(e).__name__}", retryable=True) from e

        # Ráp lại raw dict giống phản hồi không-stream để _parse dùng được.
        raw_message: dict[str, Any] = {"role": "assistant", "content": text_buf or None}
        if thinking_buf:
            raw_message["reasoning_content"] = thinking_buf
        if tool_bufs:
            raw_message["tool_calls"] = [
                {"id": b["id"], "type": "function", "function": {"name": b["name"], "arguments": b["arguments"]}}
                for _, b in sorted(tool_bufs.items())
            ]
        return {"choices": [{"message": raw_message, "finish_reason": finish_reason}], "usage": usage}

    def _parse(self, data: dict) -> Completion:
        """C5 [4]: gắn nhà cung cấp và model của cổng cho cả phản hồi thường và stream."""
        choices = data.get("choices") or []
        message = choices[0].get("message") if choices else None
        if not message:
            reason = (choices[0].get("finish_reason") if choices else None) or "không rõ"
            raise LLMError(f"{self.name} không trả nội dung ({reason})")
        calls = []
        for fc in message.get("tool_calls") or []:
            fn = fc.get("function") or {}
            try:
                args = json.loads(fn.get("arguments") or "{}")
            except json.JSONDecodeError as e:
                raise LLMError(f"{self.name} trả tham số công cụ sai JSON: {e}", retryable=True) from e
            if not isinstance(args, dict):
                raise LLMError(f"{self.name} trả tham số công cụ sai JSON: không phải object", retryable=True)
            calls.append(ToolCall(name=fn.get("name", ""), args=args, id=fc.get("id", "")))
        message.setdefault("role", "assistant")
        return Completion(text=message.get("content") or None, tool_calls=calls, raw=message,
                          usage=data.get("usage") or {}, provider=self.name, model=self.model)

    def _post(self, body: dict) -> dict:
        delay = 2.0
        for attempt in range(self._max_retries + 1):
            try:
                r = self._client.post(self._url, json=body, headers={"Authorization": f"Bearer {self._key}"})
            except httpx.HTTPError as e:
                if attempt == self._max_retries:
                    raise LLMError(f"Không gọi được {self.name}: {type(e).__name__}", retryable=True) from e
                time.sleep(delay)
                delay *= 2
                continue
            if r.status_code in RETRY_STATUS and attempt < self._max_retries:
                time.sleep(delay)
                delay *= 2
                continue
            if r.status_code >= 400:
                raise self._http_error(r)
            return r.json()
        raise LLMError(f"{self.name} quá tải, thử lại sau", retryable=True)

    def _http_error(self, r: httpx.Response) -> LLMError:
        try:
            msg = (r.json().get("error") or {}).get("message") or r.text[:200]
        except ValueError:
            msg = r.text[:200] or str(r.status_code)
        msg = msg.replace(self._key, "***")  # phòng cổng lặp lại key trong thông báo lỗi
        text = f"{self.name} trả {r.status_code}: {msg}"
        if r.status_code in (401, 403):
            text += f" (kiểm tra {self._api_key_env} / Model Limits của key)"
        elif r.status_code in UNAVAILABLE_STATUS:
            text += f" (model {self.model} tạm không có, đổi {self._model_env})"
        return LLMError(text, retryable=r.status_code in RETRY_STATUS)


def _sum_usage(a: dict, b: dict) -> dict:
    """Cộng các số đếm token (bỏ qua trường không phải số)."""
    out = dict(b)
    for k, v in a.items():
        if isinstance(v, int | float) and isinstance(b.get(k, 0), int | float):
            out[k] = v + b.get(k, 0)
    return out
