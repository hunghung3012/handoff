from functools import lru_cache
from typing import Literal

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    internal_key: str = ""
    measurer: Literal["mock", "moge"] = "mock"
    # vitl-normal (331M, chính xác, CPU ~1 phút/ảnh) | vits-normal (35M, nhanh, kém hơn)
    moge_model: str = "Ruicheng/moge-2-vitl-normal"
    # Ghim phiên bản trọng số trên HuggingFace: nhánh main của repo đã đổi (không còn model.pt ở bản mới),
    # không ghim thì lần đầu có mạng hf_hub cập nhật refs/main và bản cache cũ "biến mất".
    # cb0e8bb = bản đã đo phong2 < 2% (docs/03-services/vision.md).
    moge_revision: str = "cb0e8bbd6b1e243589717c78e750b1ba4c093acf"
    # Cache kết quả MoGe theo nội dung ảnh (đo lại cùng ảnh chạy ngay). Để trống = không cache.
    moge_cache_dir: str = ".cache/moge"


@lru_cache
def get_settings() -> Settings:
    return Settings()
