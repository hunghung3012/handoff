from functools import lru_cache
from typing import Literal

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    internal_key: str = ""
    measurer: Literal["mock", "moge"] = "mock"
    # vitl-normal (331M, chính xác, CPU ~1 phút/ảnh) | vits-normal (35M, nhanh, kém hơn)
    moge_model: str = "Ruicheng/moge-2-vitl-normal"
    # Cache kết quả MoGe theo nội dung ảnh (đo lại cùng ảnh chạy ngay). Để trống = không cache.
    moge_cache_dir: str = ".cache/moge"


@lru_cache
def get_settings() -> Settings:
    return Settings()
