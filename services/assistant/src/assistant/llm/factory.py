from ..config import Settings
from .base import LLMProvider


def create_provider(s: Settings) -> LLMProvider:
    """Chọn não theo LLM_PROVIDER. Thêm nhà cung cấp: viết lớp con LLMProvider + 1 nhánh ở đây."""
    if s.llm_provider == "gemini":
        from .gemini import GeminiProvider

        return GeminiProvider(s.gemini_api_key, s.llm_model, s.gemini_base_url, s.llm_timeout_s, thinking_level=s.llm_thinking)
    if s.llm_provider == "gateway":
        if s.llm_model not in s.llm_gateway_models:
            raise ValueError(f"LLM_MODEL '{s.llm_model}' không có trong LLM_GATEWAY_MODELS: {', '.join(s.llm_gateway_models)}")
        from .openai_compat import OpenAICompatProvider

        return OpenAICompatProvider(name="gateway", env_prefix="LLM_GATEWAY", api_key=s.llm_gateway_api_key,
                                    base_url=s.llm_gateway_base_url, model=s.llm_model, timeout_s=s.llm_timeout_s,
                                    reasoning_effort=s.llm_reasoning_effort)
    if s.llm_provider == "fake":
        from .fake import FakeProvider

        return FakeProvider()
    raise ValueError(f"Không có LLM_PROVIDER '{s.llm_provider}'")


def is_configured(s: Settings) -> bool:
    """C5 [3]: nhà cung cấp đã đủ cấu hình để gọi thật chưa (dùng cho /health và test live)."""
    if s.llm_provider == "gemini":
        return bool(s.gemini_api_key)
    if s.llm_provider == "gateway":
        return bool(s.llm_gateway_api_key and s.llm_gateway_base_url)
    return True
