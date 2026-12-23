"""Tra catalog vật liệu qua estimator (nguồn sự thật về sản phẩm + giá). Assistant không giữ dữ liệu vật liệu."""

from __future__ import annotations

from typing import Any

import httpx


class CatalogError(RuntimeError):
    pass


class CatalogClient:
    def __init__(self, base_url: str, internal_key: str = "", region: str = "da-nang", client: httpx.Client | None = None):
        self._base = base_url.rstrip("/")
        self._headers = {"x-internal-key": internal_key} if internal_key else {}
        self.region = region
        self._client = client or httpx.Client(timeout=20)
        self._materials: dict[str, dict | None] = {}
        self._categories: list[dict] | None = None

    def _get(self, path: str, params: dict | None = None) -> Any:
        try:
            r = self._client.get(f"{self._base}{path}", params=params, headers=self._headers)
        except httpx.HTTPError as e:
            raise CatalogError(f"Không gọi được catalog: {e}") from e
        if r.status_code == 404:
            return None
        if r.status_code >= 400:
            raise CatalogError(f"Catalog trả {r.status_code}")
        return r.json()

    def categories(self) -> list[dict]:
        if self._categories is None:
            self._categories = (self._get("/catalog/material-categories", {"region": self.region}) or {}).get("items", [])
        return self._categories

    def group_price(self, resource_id: str | None) -> dict | None:
        for c in self.categories():
            if c.get("resource_id") == resource_id and c.get("group_price"):
                return c["group_price"]
        return None

    def search(self, *, resource_id: str | None = None, category: str | None = None, query: str | None = None,
               size: str | None = None, brand: str | None = None, min_price: int | None = None,
               max_price: int | None = None, limit: int = 8) -> dict:
        params = {k: v for k, v in {
            "resource_id": resource_id, "category": category, "q": query, "size": size, "brand": brand,
            "min": min_price, "max": max_price, "limit": max(1, min(limit, 12)), "selectable": "true", "region": self.region,
        }.items() if v not in (None, "")}
        d = self._get("/catalog/materials", params) or {"total": 0, "items": []}
        for m in d["items"]:
            self._materials[m["id"]] = m
        return d

    def material(self, material_id: str) -> dict | None:
        if material_id not in self._materials:
            self._materials[material_id] = self._get(f"/catalog/materials/{material_id}", {"region": self.region})
        return self._materials[material_id]


def compact(m: dict) -> dict:
    """Thông tin sản phẩm gửi cho LLM (gọn, không thừa)."""
    return {k: m.get(k) for k in ("id", "name", "category", "resource_id", "size_label", "brand", "spec", "unit",
                                  "unit_price", "verified", "selectable")}
