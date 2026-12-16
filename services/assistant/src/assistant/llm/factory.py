from ..config import Settings
from .base import LLMProvider


def create_provider(s: Settings) -> LLMProvider:
    """Chọn não theo LLM_PROVIDER. Thêm nhà cung cấp: viết lớp con LLMProvider + 1 nhánh ở đây."""
    if s.llm_provider == "gemini":
        from .gemini import GeminiProvider

        return GeminiProvider(s.gemini_api_key, s.llm_model, s.gemini_base_url, s.llm_timeout_s, thinking_level=s.llm_thinking)
    if s.llm_provider == "fake":
        from .fake import FakeProvider

        return FakeProvider()
    raise ValueError(f"Không có LLM_PROVIDER '{s.llm_provider}'")
