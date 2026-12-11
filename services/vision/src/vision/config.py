from functools import lru_cache
from typing import Literal

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    internal_key: str = ""
    measurer: Literal["mock", "moge"] = "mock"


@lru_cache
def get_settings() -> Settings:
    return Settings()
