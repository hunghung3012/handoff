"""C5 [4]: chọn nhà cung cấp theo cấu hình."""

import pytest

from assistant.config import Settings
from assistant.llm.codex_app_server import CodexAppServerProvider
from assistant.llm.factory import create_provider, is_configured
from assistant.llm.fallback import FallbackProvider
from assistant.llm.openai_compat import OpenAICompatProvider


def settings(**kw):
    return Settings(_env_file=None, **kw)


def test_gateway_default_models(monkeypatch):
    """C5 [1]: kiểm tra danh sách model mặc định của gateway."""
    monkeypatch.delenv("LLM_GATEWAY_MODELS", raising=False)
    assert settings().llm_gateway_models == ["deepseek-v4.1-flash", "gpt-6-luna"]


def test_gateway_valid_model():
    p = create_provider(settings(llm_provider="gateway", llm_model="deepseek-v4.1-flash",
                                 llm_gateway_api_key="k", llm_gateway_base_url="https://gw.example/v1"))
    assert isinstance(p, OpenAICompatProvider)
    assert p.name == "gateway" and p.model == "deepseek-v4.1-flash"


def test_gateway_unknown_model():
    with pytest.raises(ValueError, match="LLM_GATEWAY_MODELS"):
        create_provider(settings(llm_provider="gateway", llm_model="gpt-xyz",
                                 llm_gateway_api_key="k", llm_gateway_base_url="https://gw.example/v1"))


def test_codex_defaults(monkeypatch):
    """C5 [4]: mặc định Codex dự phòng bằng DeepSeek, độc lập với LLM_MODEL."""
    for key in ("CODEX_BIN", "CODEX_MODEL", "CODEX_REASONING_EFFORT", "CODEX_TURN_TIMEOUT_S",
                "LLM_FALLBACK_PROVIDER", "LLM_FALLBACK_MODEL", "LLM_GATEWAY_MODELS"):
        monkeypatch.delenv(key, raising=False)
    p = create_provider(settings(llm_provider="codex", llm_model="other",
                                 llm_gateway_api_key="k", llm_gateway_base_url="https://gw.example/v1"))
    assert isinstance(p, FallbackProvider) and isinstance(p.primary, CodexAppServerProvider)
    assert (p.name, p.model) == ("codex", "gpt-6.3-astra")
    assert (p.primary.bin, p.primary.effort, p.primary.timeout_s) == ("codex", "low", 120)
    assert isinstance(p.secondary, OpenAICompatProvider)
    assert (p.secondary.name, p.secondary.model) == ("gateway", "deepseek-v4.1-flash")


def test_codex_custom_fallback_model():
    p = create_provider(settings(llm_provider="codex", llm_fallback_provider="gateway",
                                 llm_fallback_model="gpt-6-luna", llm_gateway_models=["gpt-6-luna"],
                                 llm_gateway_api_key="k", llm_gateway_base_url="https://gw.example/v1"))
    assert p.secondary.model == "gpt-6-luna"


def test_codex_invalid_fallback_model():
    with pytest.raises(ValueError, match="LLM_FALLBACK_MODEL.*LLM_GATEWAY_MODELS"):
        create_provider(settings(llm_provider="codex", llm_fallback_provider="gateway",
                                 llm_fallback_model="unknown", llm_gateway_models=["gpt-6-luna"]))


def test_codex_without_fallback():
    """C5 [4]: tắt dự phòng thì không cần key hay model hợp lệ của gateway."""
    p = create_provider(settings(llm_provider="codex", llm_fallback_provider="none",
                                 llm_gateway_api_key="", llm_gateway_base_url="", llm_gateway_models=[],
                                 codex_bin="custom-cli", codex_model="custom", codex_reasoning_effort="high",
                                 codex_turn_timeout_s=45))
    assert isinstance(p, CodexAppServerProvider)
    assert (p.bin, p.model, p.effort, p.timeout_s) == ("custom-cli", "custom", "high", 45)


def test_is_configured():
    assert is_configured(settings(llm_provider="gemini", gemini_api_key="k"))
    assert not is_configured(settings(llm_provider="gemini", gemini_api_key=""))
    assert is_configured(settings(llm_provider="gateway", llm_gateway_api_key="k", llm_gateway_base_url="u"))
    assert not is_configured(settings(llm_provider="gateway", llm_gateway_api_key="k", llm_gateway_base_url=""))
    assert not is_configured(settings(llm_provider="gateway", llm_gateway_api_key="", llm_gateway_base_url="u"))
    assert is_configured(settings(llm_provider="fake"))
