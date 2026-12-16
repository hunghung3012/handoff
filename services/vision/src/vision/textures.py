"""Thư viện mẫu bề mặt cho retexture (C3): đọc data/textures/textures.json."""

from __future__ import annotations

import json
from functools import lru_cache
from pathlib import Path

from .models import Texture


class TextureLibrary:
    def __init__(self, root: Path):
        self.root = root
        data = json.loads((root / "textures.json").read_text(encoding="utf-8"))
        self._items = [Texture.model_validate(t) for t in data["textures"]]
        self._by_id = {t.id: t for t in self._items}
        if len(self._by_id) != len(self._items):
            raise ValueError(f"Trùng id mẫu bề mặt trong {root / 'textures.json'}")
        for t in self._items:
            if not self.image_path(t).is_file():
                raise ValueError(f"Thiếu ảnh mẫu {t.id}: {t.image}")

    def all(self) -> list[Texture]:
        return list(self._items)

    def get(self, texture_id: str) -> Texture | None:
        return self._by_id.get(texture_id)

    def image_path(self, t: Texture) -> Path:
        p = (self.root / t.image).resolve()
        if self.root.resolve() not in p.parents:
            raise ValueError(f"Ảnh mẫu {t.id} nằm ngoài thư mục textures")
        return p


@lru_cache
def get_library(root: str) -> TextureLibrary:
    return TextureLibrary(Path(root))
