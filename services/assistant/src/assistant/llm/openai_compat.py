"""C5 [2]: nhà cung cấp kiểu OpenAI Chat Completions (REST qua httpx, không dùng SDK `openai`).

Dùng chung cho mọi cổng OpenAI-compatible (vd. cổng vibi.top: DeepSeek / Claude / GPT đi chung 1 lớp).
Luôn gửi `tool_choice="auto"` (cổng đo thật trả sai khi `required` / chỉ định tên, xem ADR-0016); hợp đồng
`require_tool=True` giữ bằng 1 lần nhắc trong provider.
"""

from __future__ import annotations

import json
import logging
import time
from typing import Any

import httpx

from .base import Completion, LLMError, LLMProvider, Message, ToolCall, ToolSpec
from .schema import clean_schema

log = logging.getLogger(__name__)

RETRY_STATUS = {429, 500, 502, 503, 504, 524}
UNAVAILABLE_STATUS = {503, 524}
NUDGE = "[Hệ thống] Không trả lời bằng chữ. Gọi đúng 1 công cụ trong danh sách (câu trả lời cuối dùng công cụ reply)."


class OpenAICompatProvider(LLMProvider):
    """C5 [2]: 1 lượt sinh qua `POST {base_url}/chat/completions`; cấu hình cổng = name + env_prefix + model."""

    def __init__(self, *, name: str, api_key: str, base_url: str, model: str, timeout_s: float = 90.0,
                 reasoning_effort: str | None = None, temperature: float | None = 0.3,
                 env_prefix: str = "LLM_GATEWAY", client: httpx.Client | None = None):
        if not api_key:
            raise LLMError(f"Chưa cấu hình {env_prefix}_API_KEY (đặt trong .secrets/local.env)")
        if not base_url:
            raise LLMError(f"Chưa cấu hình {env_prefix}_BASE_URL (đặt trong .secrets/local.env)")
        self.name = name
        self.model = model
        self._env_prefix = env_prefix
        self._url = base_url.rstrip("/") + "/chat/completions"
        self._key = api_key
        self._reasoning_effort = reasoning_effort
        self._temperature = temperature
        self._client = client or httpx.Client(timeout=timeout_s)

    def _messages(self, system: str, messages: list[Message]) -> list[dict]:
        out: list[dict] = [{"role": "system", "content": system}]
        for m in messages:
            if m.role == "tool":
                out += [{"role": "tool", "tool_call_id": r.call.id,
                         "content": json.dumps(r.content, ensure_ascii=False)} for r in m.tool_results]
            elif m.role == "assistant":
                if m.raw is not None:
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

    def _body(self, msgs: list[dict], tools: list[ToolSpec]) -> dict:
        body: dict[str, Any] = {"model": self.model, "messages": msgs, "stream": False}
        if tools:
            body["tools"] = [{"type": "function", "function": {
                "name": t.name, "description": t.description, "parameters": clean_schema(t.parameters)}} for t in tools]
            body["tool_choice"] = "auto"  # không bao giờ required / chỉ định tên (ADR-0016)
        if self._reasoning_effort is not None:
            body["reasoning_effort"] = self._reasoning_effort
        if self._temperature is not None:
            body["temperature"] = self._temperature
        return body

    def generate(self, system: str, messages: list[Message], tools: list[ToolSpec], *,
                 require_tool: bool = True) -> Completion:
        msgs = self._messages(system, messages)
        c = self._parse(self._post(self._body(msgs, tools)))
        if not (require_tool and tools and not c.tool_calls):
            return c
        log.info("%s: model trả chữ không gọi công cụ, nhắc gọi công cụ 1 lần", self.name)
        again = self._parse(self._post(self._body([*msgs, c.raw, {"role": "user", "content": NUDGE}], tools)))
        again.usage = _sum_usage(c.usage, again.usage)
        return again

    def _parse(self, data: dict) -> Completion:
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
                          usage=data.get("usage") or {})

    def _post(self, body: dict) -> dict:
        delay = 2.0
        for attempt in range(3):
            try:
                r = self._client.post(self._url, json=body, headers={"Authorization": f"Bearer {self._key}"})
            except httpx.HTTPError as e:
                if attempt == 2:
                    raise LLMError(f"Không gọi được {self.name}: {type(e).__name__}", retryable=True) from e
                time.sleep(delay)
                delay *= 2
                continue
            if r.status_code in RETRY_STATUS and attempt < 2:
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
            text += f" (kiểm tra {self._env_prefix}_API_KEY / Model Limits của key)"
        elif r.status_code in UNAVAILABLE_STATUS:
            text += f" (model {self.model} tạm không có, đổi LLM_MODEL)"
        return LLMError(text, retryable=r.status_code in RETRY_STATUS)


def _sum_usage(a: dict, b: dict) -> dict:
    """Cộng các số đếm token (bỏ qua trường không phải số)."""
    out = dict(b)
    for k, v in a.items():
        if isinstance(v, int | float) and isinstance(b.get(k, 0), int | float):
            out[k] = v + b.get(k, 0)
    return out
