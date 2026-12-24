"""Thư viện prompt: đọc prompts/manifest.json. Prompt là dữ liệu (file .md), không nằm trong code."""

from __future__ import annotations

import json
from functools import lru_cache
from pathlib import Path


class PromptLibrary:
    def __init__(self, root: Path):
        self.root = root
        self.manifest = json.loads((root / "manifest.json").read_text(encoding="utf-8"))
        self.version = f"{self.manifest['name']}/{self.manifest['version']}"
        self.system = "\n\n".join(self._read(f) for f in self.manifest["system"])
        # C6 [2b]: mỗi agent khai báo phạm vi và câu từ chối cùng bộ prompt có version.
        self.scope_prompt = self._read(self.manifest["scope_check"])
        self.refusal = self.manifest["refusal"]
        self.modes = {k: self._read(v) for k, v in self.manifest.get("modes", {}).items()}
        self.reply_schema = json.loads(self._read(self.manifest["reply_schema"]))
        self.reply_schema.pop("$comment", None)

    def _read(self, rel: str) -> str:
        p = (self.root / rel).resolve()
        if self.root.resolve() not in p.parents:
            raise ValueError(f"Prompt nằm ngoài thư mục prompts: {rel}")
        return p.read_text(encoding="utf-8")

    def system_prompt(self, mode: str | None = None) -> str:
        """System prompt = phần chung + chế độ 'nêu vật liệu' (luôn có thể xảy ra) + chế độ hiện tại.
        Bộ prompt không có chế độ (vd. material_import) → chỉ phần chung."""
        if mode is None or not self.modes:
            return self.system
        parts = [self.system, self.modes["named_material"]]
        if mode != "named_material":
            parts.append(self.modes[mode])
        return "\n\n".join(parts)


@lru_cache
def get_library(root: str) -> PromptLibrary:
    return PromptLibrary(Path(root))


class RoomPrompts(PromptLibrary):
    """C5 [3, 3b]: cùng một phiên bản cho đọc ảnh, phân loại và chỉnh phòng."""

    def __init__(self, root: Path):
        super().__init__(root)
        self.edit_prompt = self._read(self.manifest["edit_prompt"])
        self.edit_request = self._read(self.manifest["edit_request"])
        self.edit_schema = json.loads(self._read(self.manifest["edit_schema"]))


@lru_cache
def room_prompts(root: Path) -> RoomPrompts:
    """C5 [3]: nạp một lần từ thư mục prompt của assistant."""
    return RoomPrompts(root / "room_retexture")
