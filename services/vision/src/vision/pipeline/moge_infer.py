"""Chạy MoGe-2 cho 1 ảnh, nạp model 1 lần cho cả process, cache kết quả theo nội dung ảnh.

Giống eval_pairs.moge_cached: load_image(path, 1024), FOV lấy từ EXIF, lưu points/normal/mask/
depth/intrinsics ra .npz. Khoá cache = sha256 của bytes ảnh + tên model (đổi tên file vẫn trúng cache).
"""

from __future__ import annotations

import hashlib
import threading
from pathlib import Path

import numpy as np

from . import room_measure as geom
from .errors import ModelUnavailable

_lock = threading.Lock()


class MoGeInfer:
    def __init__(self, model_name: str, cache_dir: Path | None, resolution_level: int = 9,
                 revision: str | None = None):
        self.model_name = model_name
        self.revision = revision
        self.cache_dir = cache_dir
        self.resolution_level = resolution_level
        self._checkpoint: str | None = None

    def checkpoint(self) -> str:
        """Đường dẫn file model.pt của đúng phiên bản đã ghim (dùng cache, chỉ tải khi chưa có)."""
        if self._checkpoint is None:
            from huggingface_hub import hf_hub_download
            from huggingface_hub.errors import HfHubHTTPError, LocalEntryNotFoundError

            try:
                self._checkpoint = hf_hub_download(self.model_name, "model.pt", revision=self.revision)
            except (LocalEntryNotFoundError, HfHubHTTPError, OSError) as e:
                raise ModelUnavailable(
                    f"Chưa nạp được model đo {self.model_name}@{(self.revision or 'main')[:7]}: {e}"
                ) from e
        return self._checkpoint

    def _cache_path(self, path: str) -> Path | None:
        if not self.cache_dir:
            return None
        key = f"{self.model_name}@{self.revision or 'main'}".encode()
        h = hashlib.sha256(Path(path).read_bytes() + key).hexdigest()[:32]
        return self.cache_dir / f"{h}.npz"

    def __call__(self, path: str) -> dict:
        c = self._cache_path(path)
        if c and c.exists():
            z = np.load(c)
            return {k: z[k] for k in z.files}
        rgb = geom.load_image(path, 1024)
        # Nạp model + suy luận giữ khoá: model dùng chung, CPU chạy song song chỉ chậm thêm.
        with _lock:
            model, dev = geom.load_model(self.checkpoint())
            o = geom.run_moge(rgb, model, dev, fov_x=geom.fov_from_exif(path),
                              resolution_level=self.resolution_level)
        o = {k: o[k] for k in ("points", "normal", "mask", "depth", "intrinsics")}
        if c:
            c.parent.mkdir(parents=True, exist_ok=True)
            np.savez_compressed(c, **o)
        return o
