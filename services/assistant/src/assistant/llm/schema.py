"""Làm sạch JSON Schema dùng chung cho mọi nhà cung cấp LLM."""

from __future__ import annotations

from typing import Any


def clean_schema(s: Any) -> Any:
    """C5 [1]: JSON Schema → dạng nhà cung cấp nhận (bỏ khoá `$…` như $comment, giữ type/enum/items/properties/required)."""
    if isinstance(s, dict):
        return {k: clean_schema(v) for k, v in s.items() if not k.startswith("$")}
    if isinstance(s, list):
        return [clean_schema(x) for x in s]
    return s
