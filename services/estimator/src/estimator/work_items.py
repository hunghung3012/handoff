"""C2 [1.5]: tra cứu việc theo nhóm, tên, mã và giá trực tiếp trong catalog hiện tại."""

from collections import Counter
from datetime import date
from decimal import Decimal
from functools import lru_cache

from .catalog import Catalog, WorkItem
from .config import get_settings
from .engine import calculate
from .materials import fold
from .models import CalcItem, CalcLine, CalcRequest


@lru_cache(maxsize=6)
def _unit_lines(catalog: Catalog, region: str) -> dict[str, CalcLine]:
    """C2 [1.5]: một lượt engine mỗi vùng. J1 thay instance catalog nên không dùng lại giá cũ."""
    items = [
        CalcItem(room="", surface=w.surfaces[0] if w.surfaces else "other", work=w.code, quantity=Decimal(1))
        for w in catalog.work_items.values()
    ]
    if not items:
        return {}
    result = calculate(CalcRequest(region=region, items=items), catalog, date.today(), get_settings().stale_after_days)
    return {line.norm_code: line for line in result.lines}


@lru_cache(maxsize=2)
def _search_index(catalog: Catalog) -> dict[str, tuple[str, str]]:
    """C2 [1.5]: chuẩn hóa nhãn, từ khóa và tên nhóm một lần cho mỗi catalog."""
    return {
        w.code: (fold(w.label), fold(f"{w.code} {w.label} {w.search} {catalog.work_groups[w.group]}"))
        for w in catalog.work_items.values()
    }


def _summary(catalog: Catalog, w: WorkItem, line: CalcLine) -> dict:
    """C2 [1.5]: phản ánh giá thực của vùng sau cả những lần nạp J1."""
    return {
        "code": w.code, "label": w.label, "group": w.group, "kind": w.kind, "unit": w.unit,
        "surfaces": [{"surface": s, "work": catalog.work_key(s, w.code)} for s in w.surfaces],
        "common_rank": w.common_rank, "note": w.note, "unit_price": line.direct_cost.median,
        "has_estimated": any(r.price_basis == "estimated" for r in line.resources),
    }


def list_work_items(catalog: Catalog, region: str, q: str | None, group: str | None,
                    kind: str | None, common: bool, offset: int, limit: int) -> dict:
    """C2 [1.5]: đếm nhóm trước khi lọc group và phân trang sau khi sắp xếp."""
    lines = _unit_lines(catalog, region)
    index = _search_index(catalog)
    terms = fold(q).split()
    counts = Counter()
    matches = []
    for w in catalog.work_items.values():
        if (kind and w.kind != kind) or (common and w.common_rank is None):
            continue
        label, text = index[w.code]
        if not all(term in text for term in terms):
            continue
        counts[w.group] += 1
        if group and w.group != group:
            continue
        priority = 0
        if terms and not common:
            if all(term in w.code.lower() for term in terms):
                priority = 0
            elif all(term in label for term in terms):
                priority = 1
            else:
                priority = 2
        rank = w.common_rank if common or terms else None
        matches.append((priority, rank is None, rank, w.code))
    matches.sort()
    return {
        "region": region, "total": len(matches), "offset": offset, "limit": limit,
        "groups": [{"id": gid, "name": name, "count": counts[gid]} for gid, name in catalog.work_groups.items()],
        "items": [_summary(catalog, catalog.work_items[code], lines[code])
                  for *_, code in matches[offset:offset + limit]],
    }


def work_detail(catalog: Catalog, region: str, code: str) -> dict | None:
    """C2 [1.5]: hao phí, đơn giá và thành tiền cho một đơn vị công việc."""
    w = catalog.work_items.get(code)
    if w is None:
        return None
    line = _unit_lines(catalog, region)[code]
    return {
        "region": region, **_summary(catalog, w, line),
        "resources": [
            {**r.model_dump(), "name": catalog.resource_names.get(r.id, {
                "other_material": "Vật liệu khác", "other_machine": "Máy khác",
            }.get(r.id, r.id)), "category_id": catalog.resource_categories.get(r.id)}
            for r in line.resources
        ],
    }
