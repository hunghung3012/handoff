"""C5 [4]: chọn nhà cung cấp theo cấu hình."""

import shutil

import pytest

from assistant.config import SERVICE_ROOT, Settings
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


@pytest.mark.parametrize(("binary", "fallback", "key", "url", "expected"), [
    ("cli", "none", "", "", True),
    ("cli", "gateway", "", "", True),
    (None, "gateway", "k", "u", True),
    (None, "gateway", "k", "", False),
    (None, "gateway", "", "u", False),
    (None, "none", "k", "u", False),
])
def test_codex_configured(monkeypatch, binary, fallback, key, url, expected):
    """C5 [5]: tìm đúng CODEX_BIN hoặc dùng cổng có đủ cấu hình khi bật dự phòng."""
    monkeypatch.setattr(shutil, "which", lambda name: binary if name == "custom-cli" else None)
    s = settings(llm_provider="codex", codex_bin="custom-cli", llm_fallback_provider=fallback,
                 llm_gateway_api_key=key, llm_gateway_base_url=url)
    assert is_configured(s) is expected


def test_example_defaults_to_gateway():
    """C5 [5]: chỉ một LLM_PROVIDER có hiệu lực trong mẫu, Codex là ví dụ tuỳ chọn."""
    lines = (SERVICE_ROOT / ".env.example").read_text(encoding="utf-8").splitlines()
    assert [line for line in lines if line.startswith("LLM_PROVIDER=")] == ["LLM_PROVIDER=gateway"]
    assert "# LLM_PROVIDER=codex" in lines
    assert {"CODEX_MODEL=gpt-6.3-astra", "CODEX_REASONING_EFFORT=low", "CODEX_TURN_TIMEOUT_S=120",
            "LLM_FALLBACK_PROVIDER=gateway", "LLM_FALLBACK_MODEL=deepseek-v4.1-flash"} <= set(lines)
