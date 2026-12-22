import shutil

from ..config import Settings
from .base import LLMProvider
from .fallback import FallbackProvider
from .openai_compat import OpenAICompatProvider


def _gateway(s: Settings, model: str, setting: str) -> LLMProvider:
    """C5 [4]: kiểm tra cùng danh sách model cho cả cổng chính và cổng dự phòng."""
    if model not in s.llm_gateway_models:
        raise ValueError(f"{setting} '{model}' không có trong LLM_GATEWAY_MODELS: {', '.join(s.llm_gateway_models)}")
    return OpenAICompatProvider(name="gateway", env_prefix="LLM_GATEWAY", api_key=s.llm_gateway_api_key,
                                base_url=s.llm_gateway_base_url, model=model, timeout_s=s.llm_timeout_s,
                                reasoning_effort=s.llm_reasoning_effort)


def create_provider(s: Settings) -> LLMProvider:
    """C5 [1]: Cockpit, bridge và Codex dùng chung dự phòng qua gateway."""
    if s.llm_provider == "gemini":
        from .gemini import GeminiProvider

        return GeminiProvider(s.gemini_api_key, s.llm_model, s.gemini_base_url, s.llm_timeout_s, thinking_level=s.llm_thinking)
    if s.llm_provider == "gateway":
        return _gateway(s, s.llm_model, "LLM_MODEL")
    if s.llm_provider == "fake":
        from .fake import FakeProvider

        return FakeProvider()

    primary: LLMProvider
    if s.llm_provider == "cockpit":
        primary = OpenAICompatProvider(
            name="cockpit", env_prefix="COCKPIT", api_key=s.cockpit_api_key,
            base_url=s.cockpit_base_url, model=s.cockpit_model, timeout_s=s.cockpit_timeout_s,
            tool_choice_required=True, max_retries=0,
        )
    elif s.llm_provider == "bridge":
        primary = OpenAICompatProvider(
            name="bridge", env_prefix="AI_BRIDGE", api_key=s.internal_key, api_key_env="INTERNAL_KEY",
            base_url=s.ai_bridge_base_url, model=s.ai_bridge_model, timeout_s=s.llm_timeout_s,
            tool_choice_required=True, max_retries=0,
        )
    elif s.llm_provider == "codex":
        from .codex_app_server import CodexAppServerProvider

        primary = CodexAppServerProvider(bin=s.codex_bin, model=s.codex_model,
                                         effort=s.codex_reasoning_effort, timeout_s=s.codex_turn_timeout_s)
    else:
        raise ValueError(f"Không có LLM_PROVIDER '{s.llm_provider}'")
    if s.llm_fallback_provider == "none":
        return primary
    return FallbackProvider(primary, _gateway(s, s.llm_fallback_model, "LLM_FALLBACK_MODEL"))


def codex_found(s: Settings) -> bool:
    """C5 [5]: chỉ tìm CLI trên máy, không chạy tiến trình hay kiểm tra đăng nhập."""
    return shutil.which(s.codex_bin) is not None


def is_configured(s: Settings, *, found: bool | None = None) -> bool:
    """C5 [1]: kiểm tra khoá và URL của các cổng HTTP được chọn.

    /health truyền lại kết quả tìm CLI để cả hai trường dùng chung một lần kiểm tra.
    """
    if s.llm_provider == "gemini":
        return bool(s.gemini_api_key)
    gateway_ready = bool(s.llm_gateway_api_key and s.llm_gateway_base_url)
    if s.llm_provider == "gateway":
        return gateway_ready
    if s.llm_provider in ("cockpit", "bridge"):
        if s.llm_fallback_provider == "gateway" and not gateway_ready:
            return False
        if s.llm_provider == "cockpit":
            return bool(s.cockpit_api_key and s.cockpit_base_url)
        return bool(s.internal_key and s.ai_bridge_base_url)
    if s.llm_provider == "codex":
        if found is None:
            found = codex_found(s)
        return found or (s.llm_fallback_provider == "gateway" and gateway_ready)
    return True
