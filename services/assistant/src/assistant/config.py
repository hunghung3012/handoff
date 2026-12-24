from functools import lru_cache
from pathlib import Path
from typing import Literal

from pydantic_settings import BaseSettings, SettingsConfigDict

SERVICE_ROOT = Path(__file__).resolve().parents[2]


class Settings(BaseSettings):
    """C5 [1]: chọn nguồn LLM chung cho chat và nhập vật liệu."""

    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    internal_key: str = ""
    llm_provider: Literal["gemini", "gateway", "codex", "cockpit", "bridge", "fake"] = "gateway"
    # Ghim phiên bản (hung chốt 2026-12-16): kết quả ổn định khi demo / bảo vệ. C5 [5]: mặc định qua cổng (ADR-0016).
    llm_model: str = "deepseek-v4.1-flash"
    llm_timeout_s: float = 120.0
    cockpit_base_url: str = "http://localhost:63888/v1"
    cockpit_api_key: str = ""
    cockpit_model: str = "gpt-6.3-astra"
    cockpit_timeout_s: float = 60.0
    ai_bridge_base_url: str = "http://localhost:8004/v1"
    ai_bridge_model: str = "gpt-6.3-astra"
    codex_bin: str = "codex"
    codex_model: str = "gpt-6.3-astra"
    codex_reasoning_effort: Literal["low", "medium", "high"] = "low"
    codex_turn_timeout_s: float = 120.0
    llm_fallback_provider: Literal["gateway", "none"] = "gateway"
    llm_fallback_model: str = "deepseek-v4.1-flash"
    # Chỉ Gemini: mức suy nghĩ (Gemini 3: minimal | low | medium | high). Trống = mặc định của model.
    llm_thinking: str | None = "low"
    gemini_api_key: str = ""
    gemini_base_url: str = "https://generativelanguage.googleapis.com/v1beta"
    # C5 [3]: cổng kiểu OpenAI (vibi.top). Key + base URL đặt trong .secrets/local.env.
    llm_gateway_api_key: str = ""
    llm_gateway_base_url: str = ""
    # Các model key cho phép (khớp màn "Model Limits"). Sai tên → báo lỗi lúc khởi động, không đợi lượt chat.
    llm_gateway_models: list[str] = ["deepseek-v4.1-flash", "gpt-6-luna"]
    # none = tắt suy nghĩ (nhanh, khuyên dùng). low|high|max = bật (chậm hơn, phải gửi lại reasoning_content).
    llm_reasoning_effort: Literal["none", "low", "high", "max"] = "none"
    estimator_url: str = "http://localhost:8001"
    prompts_dir: str = str(SERVICE_ROOT / "prompts")
    # Bộ prompt nhập vật liệu qua AI (C1, số 13), manifest + version riêng.
    import_prompts_dir: str = str(SERVICE_ROOT / "prompts" / "material_import")
    # C5 [2]: nguồn ảnh độc lập với cấu hình dự phòng của chat.
    image_generator: Literal["placeholder", "cockpit", "bridge"] = "placeholder"
    cockpit_image_model: str = "gpt-image-2.5"
    image_timeout_s: float = 180.0
    # Số vòng gọi công cụ tối đa trong 1 lượt (chặn vòng lặp vô hạn / tốn phí).
    max_tool_steps: int = 8


@lru_cache
def get_settings() -> Settings:
    return Settings()
