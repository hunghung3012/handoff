"""Gemini (Google AI Studio, REST generateContent + function calling)."""

from __future__ import annotations

import time
from typing import Any

import httpx

from .base import (
    SHORT_OUTPUT_TOKENS,
    Completion,
    LLMError,
    LLMProvider,
    Message,
    ToolCall,
    ToolSpec,
    short_request,
)
from .schema import clean_schema

RETRY_STATUS = {429, 500, 503}


class GeminiProvider(LLMProvider):
    name = "gemini"

    def __init__(self, api_key: str, model: str, base_url: str, timeout_s: float = 90.0,
                 client: httpx.Client | None = None, thinking_level: str | None = None):
        if not api_key:
            raise LLMError("Chưa cấu hình GEMINI_API_KEY (đặt trong .secrets/local.env)")
        self.model = model
        self._url = f"{base_url}/models/{model}:generateContent"
        self._key = api_key
        self._thinking = thinking_level
        self._client = client or httpx.Client(timeout=timeout_s)

    def _contents(self, messages: list[Message]) -> list[dict]:
        """C5 [2]: dựng lại tin nhắn khi raw thuộc nhà cung cấp khác."""
        out = []
        for m in messages:
            if m.role == "assistant" and m.raw is not None and m.raw_provider in (None, self.name):
                out.append(m.raw)  # gửi lại nguyên văn (có thoughtSignature của Gemini 3)
                continue
            parts: list[dict] = []
            if m.role == "tool":
                parts = [{"functionResponse": {"name": r.call.name, "response": r.content}} for r in m.tool_results]
                out.append({"role": "user", "parts": parts})
                continue
            if m.text:
                parts.append({"text": m.text})
            parts += [{"inline_data": {"mime_type": i.mime, "data": i.data_b64}} for i in m.images]
            parts += [{"functionCall": {"name": c.name, "args": c.args}} for c in m.tool_calls]
            out.append({"role": "model" if m.role == "assistant" else "user", "parts": parts})
        return out

    def generate(self, system: str, messages: list[Message], tools: list[ToolSpec], *,
                 require_tool: bool = True) -> Completion:
        body: dict[str, Any] = {
            "systemInstruction": {"parts": [{"text": system}]},
            "contents": self._contents(messages),
            "generationConfig": {"temperature": 0.3},
        }
        if self._thinking:  # Gemini 3: low = nhanh hơn nhiều, đủ cho tra cứu + chọn vật liệu
            body["generationConfig"]["thinkingConfig"] = {"thinkingLevel": self._thinking}
        if short_request(tools):
            body["generationConfig"]["maxOutputTokens"] = SHORT_OUTPUT_TOKENS
            if self._thinking:
                body["generationConfig"]["thinkingConfig"] = {"thinkingLevel": "low"}
        if tools:
            body["tools"] = [{"functionDeclarations": [
                {"name": t.name, "description": t.description, "parameters": clean_schema(t.parameters)} for t in tools
            ]}]
            body["toolConfig"] = {"functionCallingConfig": {"mode": "ANY" if require_tool else "AUTO"}}
        data = self._post(body)
        cands = data.get("candidates") or []
        if not cands or not cands[0].get("content"):
            reason = (cands[0].get("finishReason") if cands else None) or data.get("promptFeedback", {}).get("blockReason")
            raise LLMError(f"Gemini không trả nội dung ({reason or 'không rõ'})")
        content = cands[0]["content"]
        texts, calls = [], []
        for i, p in enumerate(content.get("parts", [])):
            if "text" in p and not p.get("thought"):
                texts.append(p["text"])
            if "functionCall" in p:
                fc = p["functionCall"]
                calls.append(ToolCall(name=fc["name"], args=fc.get("args") or {}, id=f"call_{i}"))
        content.setdefault("role", "model")
        return Completion(text="\n".join(texts) or None, tool_calls=calls, raw=content,
                          usage=data.get("usageMetadata") or {})

    def _post(self, body: dict) -> dict:
        delay = 2.0
        for attempt in range(3):
            try:
                r = self._client.post(self._url, json=body, headers={"x-goog-api-key": self._key})
            except httpx.HTTPError as e:
                if attempt == 2:
                    raise LLMError(f"Không gọi được Gemini: {e}", retryable=True) from e
                time.sleep(delay)
                delay *= 2
                continue
            if r.status_code in RETRY_STATUS and attempt < 2:
                time.sleep(delay)
                delay *= 2
                continue
            if r.status_code >= 400:
                msg = r.json().get("error", {}).get("message", r.text[:200]) if r.content else str(r.status_code)
                raise LLMError(f"Gemini trả {r.status_code}: {msg}", retryable=r.status_code in RETRY_STATUS)
            return r.json()
        raise LLMError("Gemini quá tải, thử lại sau", retryable=True)
