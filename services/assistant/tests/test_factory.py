"""C5 [4]: chọn nhà cung cấp theo cấu hình."""

import pytest

from assistant.config import Settings
from assistant.llm.factory import create_provider, is_configured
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


def test_is_configured():
    assert is_configured(settings(llm_provider="gemini", gemini_api_key="k"))
    assert not is_configured(settings(llm_provider="gemini", gemini_api_key=""))
    assert is_configured(settings(llm_provider="gateway", llm_gateway_api_key="k", llm_gateway_base_url="u"))
    assert not is_configured(settings(llm_provider="gateway", llm_gateway_api_key="k", llm_gateway_base_url=""))
    assert not is_configured(settings(llm_provider="gateway", llm_gateway_api_key="", llm_gateway_base_url="u"))
    assert is_configured(settings(llm_provider="fake"))
