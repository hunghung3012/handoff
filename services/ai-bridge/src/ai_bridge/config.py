from pathlib import Path

from pydantic import Field, PositiveFloat, PositiveInt
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """C5 [2]: giới hạn tiến trình và thời gian chờ của bridge trên máy dev."""

    model_config = SettingsConfigDict(env_file=".env", extra="ignore", allow_inf_nan=False)

    internal_key: str = Field(default="", repr=False)
    codex_bin: str = Field(default="codex", min_length=1)
    codex_home: Path = Field(default_factory=lambda: Path.home() / ".codex")
    ai_bridge_model: str = Field(default="gpt-6.3-astra", min_length=1)
    ai_bridge_idle_s: PositiveFloat = 600
    ai_bridge_concurrency: PositiveInt = 1
    ai_bridge_timeout_s: PositiveFloat = 120
    ai_bridge_image_timeout_s: PositiveFloat = 240
