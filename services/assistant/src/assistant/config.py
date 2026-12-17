from functools import lru_cache
from pathlib import Path
from typing import Literal

from pydantic_settings import BaseSettings, SettingsConfigDict

SERVICE_ROOT = Path(__file__).resolve().parents[2]


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    internal_key: str = ""
    llm_provider: Literal["gemini", "fake"] = "gemini"
    # Ghim phiên bản (hung chốt 2026-12-16): kết quả ổn định khi demo / bảo vệ.
    llm_model: str = "gemini-3.5-flash"
    llm_timeout_s: float = 90.0
    # Mức suy nghĩ của model (Gemini 3: minimal | low | medium | high). Trống = mặc định của model.
    llm_thinking: str | None = "low"
    gemini_api_key: str = ""
    gemini_base_url: str = "https://generativelanguage.googleapis.com/v1beta"
    estimator_url: str = "http://localhost:8001"
    prompts_dir: str = str(SERVICE_ROOT / "prompts")
    # Bộ prompt nhập vật liệu qua AI (C1, số 13), manifest + version riêng.
    import_prompts_dir: str = str(SERVICE_ROOT / "prompts" / "material_import")
    image_generator: Literal["placeholder"] = "placeholder"
    # Số vòng gọi công cụ tối đa trong 1 lượt (chặn vòng lặp vô hạn / tốn phí).
    max_tool_steps: int = 8


@lru_cache
def get_settings() -> Settings:
    return Settings()
