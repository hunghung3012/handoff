from functools import lru_cache
from pathlib import Path

from pydantic_settings import BaseSettings, SettingsConfigDict

REPO_ROOT = Path(__file__).resolve().parents[4]


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    internal_key: str = ""
    data_dir: Path = REPO_ROOT / "data"
    stale_after_days: int = 180


@lru_cache
def get_settings() -> Settings:
    return Settings()
