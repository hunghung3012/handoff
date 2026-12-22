import pytest

from assistant.catalog import CatalogClient
from assistant.llm.base import Completion, ToolCall
from assistant.llm.fake import FakeProvider

PRODUCTS = {
    "gach-lat-nen:a": {"id": "gach-lat-nen:a", "name": "Gạch lát vân đá 60x60", "category": "Gạch lát nền", "resource_id": "tile_floor",
                       "size_label": "600x600 mm", "unit": "m2", "unit_price": 200000, "verified": True, "selectable": True},
    "gach-lat-nen:b": {"id": "gach-lat-nen:b", "name": "Gạch chống trơn 30x30", "category": "Gạch lát nền", "resource_id": "tile_floor",
                       "size_label": "300x300 mm", "unit": "m2", "unit_price": 150000, "verified": True, "selectable": True},
    "gach-op-tuong:c": {"id": "gach-op-tuong:c", "name": "Gạch ốp trắng 30x60", "category": "Gạch ốp tường", "resource_id": "tile_wall",
                        "size_label": "300x600 mm", "unit": "m2", "unit_price": 180000, "verified": True, "selectable": True},
}


class InScopeFake(FakeProvider):
    """C6 [2b]: kịch bản nghiệp vụ chỉ đếm các vòng agent. Test hai lớp dùng FakeProvider trực tiếp."""

    def generate(self, system, messages, tools, *, require_tool=True):
        if [t.name for t in tools] == ["scope_check"]:
            return Completion(None, [ToolCall("scope_check", {"scope": "in", "reason": "đúng nghiệp vụ"})])
        return super().generate(system, messages, tools, require_tool=require_tool)


class FakeCatalog(CatalogClient):
    """Catalog trong RAM (không gọi estimator)."""

    def __init__(self):
        super().__init__("http://catalog.invalid")
        self.searches: list[dict] = []

    def categories(self):
        return [{"id": "gach-lat-nen", "name": "Gạch lát nền", "resource_id": "tile_floor",
                 "group_price": {"min": 150000, "median": 200000, "max": 300000}}]

    def search(self, **kw):
        self.searches.append(kw)
        items = [p for p in PRODUCTS.values() if not kw.get("resource_id") or p["resource_id"] == kw["resource_id"]]
        return {"total": len(items), "items": items}

    def material(self, material_id):
        return PRODUCTS.get(material_id)


CTX = {
    "project_name": "Nhà anh An",
    "rooms": [{"id": "r1", "name": "Phòng khách", "floor_m2": "24.00"}, {"id": "r2", "name": "WC", "floor_m2": "4.00"}],
    "works": [
        {"surface": "floor", "work": "tile", "name": "Lát nền gạch", "resources": ["tile_floor", "mortar_bed"]},
        {"surface": "wall", "work": "tile", "name": "Ốp tường gạch", "resources": ["tile_wall", "mortar_bed"]},
    ],
}


@pytest.fixture
def catalog():
    return FakeCatalog()
