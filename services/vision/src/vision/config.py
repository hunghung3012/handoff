from functools import lru_cache
from pathlib import Path
from typing import Literal

from pydantic_settings import BaseSettings, SettingsConfigDict

REPO_ROOT = Path(__file__).resolve().parents[4]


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
    # C3 xem trước vật liệu. Để trống = theo MEASURER (máy đo thật thì retexture thật).
    retexturer: Literal["mock", "moge"] | None = None
    textures_dir: str = str(REPO_ROOT / "data" / "textures")
    # B6 đánh giá tình trạng tường: mock | vit (vit cần uv sync --extra ml + file trọng số).
    wall_assessor: Literal["mock", "vit"] = "mock"
    wall_model_path: str = str(REPO_ROOT / "services" / "vision" / "models" / "wall_quality" / "best_model.pth")
    # Ghim đúng bản trọng số đã đánh giá (models/wall_quality/README.md). Để trống = không kiểm.
    wall_model_sha256: str = "a439a24223257d12e12ed2cf1131a3cecc1a9fa900a4befb852d7cbdd8c0e121"

    @property
    def retexturer_kind(self) -> str:
        return self.retexturer or self.measurer


@lru_cache
def get_settings() -> Settings:
    return Settings()
