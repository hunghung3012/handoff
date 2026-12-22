import shutil

from ..config import Settings
from .base import LLMProvider


def _gateway(s: Settings, model: str, setting: str) -> LLMProvider:
    """C5 [4]: kiểm tra cùng danh sách model cho cả cổng chính và cổng dự phòng."""
    from .openai_compat import OpenAICompatProvider

    if model not in s.llm_gateway_models:
        raise ValueError(f"{setting} '{model}' không có trong LLM_GATEWAY_MODELS: {', '.join(s.llm_gateway_models)}")
    return OpenAICompatProvider(name="gateway", env_prefix="LLM_GATEWAY", api_key=s.llm_gateway_api_key,
                                base_url=s.llm_gateway_base_url, model=model, timeout_s=s.llm_timeout_s,
                                reasoning_effort=s.llm_reasoning_effort)


def create_provider(s: Settings) -> LLMProvider:
    """C5 [4]: chọn nhà cung cấp chính và chỉ tạo dự phòng khi Codex bật cổng dự phòng."""
    if s.llm_provider == "gemini":
        from .gemini import GeminiProvider

        return GeminiProvider(s.gemini_api_key, s.llm_model, s.gemini_base_url, s.llm_timeout_s, thinking_level=s.llm_thinking)
    if s.llm_provider == "gateway":
        return _gateway(s, s.llm_model, "LLM_MODEL")
    if s.llm_provider == "codex":
        from .codex_app_server import CodexAppServerProvider
        from .fallback import FallbackProvider

        primary = CodexAppServerProvider(bin=s.codex_bin, model=s.codex_model,
                                         effort=s.codex_reasoning_effort, timeout_s=s.codex_turn_timeout_s)
        if s.llm_fallback_provider == "none":
            return primary
        return FallbackProvider(primary, _gateway(s, s.llm_fallback_model, "LLM_FALLBACK_MODEL"))
    if s.llm_provider == "fake":
        from .fake import FakeProvider

        return FakeProvider()
    raise ValueError(f"Không có LLM_PROVIDER '{s.llm_provider}'")


def codex_found(s: Settings) -> bool:
    """C5 [5]: chỉ tìm CLI trên máy, không chạy tiến trình hay kiểm tra đăng nhập."""
    return shutil.which(s.codex_bin) is not None


def is_configured(s: Settings, *, found: bool | None = None) -> bool:
    """C5 [5]: Codex dùng được khi tìm thấy CLI hoặc có đủ key và URL cho cổng dự phòng.

    /health truyền lại kết quả tìm CLI để cả hai trường dùng chung một lần kiểm tra.
    """
    if s.llm_provider == "gemini":
        return bool(s.gemini_api_key)
    gateway_ready = bool(s.llm_gateway_api_key and s.llm_gateway_base_url)
    if s.llm_provider == "gateway":
        return gateway_ready
    if s.llm_provider == "codex":
        if found is None:
            found = codex_found(s)
        return found or (s.llm_fallback_provider == "gateway" and gateway_ready)
    return True
