"""Công cụ LLM được gọi. Mọi dữ liệu vật liệu đi qua đây → AI chỉ thấy sản phẩm có thật."""

from __future__ import annotations

from typing import Any

from .catalog import CatalogClient, compact
from .llm.base import ToolSpec

SEARCH = ToolSpec(
    name="search_materials",
    description=(
        "Tìm sản phẩm vật liệu trong catalog (chỉ trả sản phẩm chọn được). Dùng resource_id của công việc "
        "(vd. tile_floor, tile_wall, paint_interior, gypsum_board_9mm) để đúng nhóm; query là từ khoá không dấu được "
        "(vd. 'van go', 'chong tron'); size dạng '600x600 mm'. Trả kèm group_price (min/median/max đ/đơn vị của nhóm) "
        "để so phân khúc."
    ),
    parameters={
        "type": "object",
        "properties": {
            "resource_id": {"type": "string"},
            "category": {"type": "string"},
            "query": {"type": "string"},
            "size": {"type": "string"},
            "brand": {"type": "string"},
            "min_price": {"type": "integer"},
            "max_price": {"type": "integer"},
            "limit": {"type": "integer", "description": "1-12, mặc định 8"},
        },
    },
)

CATEGORIES = ToolSpec(
    name="list_material_categories",
    description="Các nhóm vật liệu trong catalog: id, tên, resource_id, kích thước và hãng có sẵn, khoảng giá nhóm.",
    parameters={"type": "object", "properties": {}},
)

GET = ToolSpec(
    name="get_material",
    description="Chi tiết 1 sản phẩm theo material_id (đã thấy trong kết quả tìm).",
    parameters={"type": "object", "properties": {"material_id": {"type": "string"}}, "required": ["material_id"]},
)


def reply_tool(schema: dict) -> ToolSpec:
    return ToolSpec(
        name="reply",
        description="Câu trả lời cuối cùng của lượt này cho người dùng (bắt buộc gọi đúng 1 lần để kết thúc lượt).",
        parameters=schema,
    )


class ToolBox:
    def __init__(self, catalog: CatalogClient):
        self.catalog = catalog
        self.specs = [SEARCH, CATEGORIES, GET]

    def run(self, name: str, args: dict[str, Any]) -> dict[str, Any]:
        try:
            if name == "search_materials":
                d = self.catalog.search(**{k: v for k, v in args.items() if k in SEARCH.parameters["properties"]})
                return {
                    "total": d.get("total", 0),
                    "items": [compact(m) for m in d.get("items", [])],
                    "group_price": self.catalog.group_price(args.get("resource_id")),
                }
            if name == "list_material_categories":
                return {"items": [
                    {k: c.get(k) for k in ("id", "name", "unit", "resource_id", "sizes", "brands", "group_price")}
                    for c in self.catalog.categories()
                ]}
            if name == "get_material":
                m = self.catalog.material(str(args.get("material_id", "")))
                return {"item": compact(m)} if m else {"error": "Không có sản phẩm này trong catalog"}
        except TypeError as e:
            return {"error": f"Tham số sai: {e}"}
        return {"error": f"Không có công cụ '{name}'"}
