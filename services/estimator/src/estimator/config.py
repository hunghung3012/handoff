from functools import lru_cache
from pathlib import Path
from typing import Literal

from pydantic_settings import BaseSettings, SettingsConfigDict

REPO_ROOT = Path(__file__).resolve().parents[4]


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    internal_key: str = ""
    data_dir: Path = REPO_ROOT / "data"
    stale_after_days: int = 180
    # files: đọc data/norms + data/prices (số mẫu, dùng cho test/CI). db: đọc schema catalog trong Postgres.
    catalog_source: Literal["files", "db"] = "files"
    database_url: str = ""
    catalog_schema: str = "catalog"
    # Bảng giá dùng khi request không ghi kỳ: mới nhất theo as_of của khu vực.


@lru_cache
def get_settings() -> Settings:
    return Settings()
