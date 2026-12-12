"""Công thức dự toán. Xem docs/03-services/estimator.md. Mọi số là Decimal, ra ngoài là số nguyên đồng."""

from datetime import date
from decimal import ROUND_HALF_UP, Decimal

from .catalog import Catalog
from .models import (
    CalcLine,
    CalcRequest,
    CalcResponse,
    DeltaRequest,
    DeltaResponse,
    Money3,
    ResourceLine,
    Totals,
)

TIERS = ("min", "median", "max")
HUNDRED = Decimal(100)


class EstimateError(ValueError):
    """Lỗi nghiệp vụ (thiếu định mức, thiếu giá). API trả 422."""


def to_vnd(x: Decimal) -> int:
    return int(x.quantize(Decimal(1), rounding=ROUND_HALF_UP))


def _m3(values: dict[str, Decimal]) -> Money3:
    return Money3(**{t: to_vnd(values[t]) for t in TIERS})


def _pct(base: Money3, pct: Decimal) -> Money3:
    return Money3(**{t: to_vnd(Decimal(getattr(base, t)) * pct / HUNDRED) for t in TIERS})


def _add(*parts: Money3) -> Money3:
    return Money3(**{t: sum(getattr(p, t) for p in parts) for t in TIERS})


def calculate(req: CalcRequest, catalog: Catalog, today: date, stale_after_days: int) -> CalcResponse:
    table = catalog.price_table(req.region, req.period)
    if table is None:
        raise EstimateError(f"Không có bảng giá cho khu vực '{req.region}' kỳ '{req.period}'")

    warnings: list[str] = []
    if not table.verified:
        warnings.append(f"Bảng giá {table.region} {table.period} chưa được xác minh: {table.source}")
    stale = (today - table.as_of).days > stale_after_days
    if stale:
        warnings.append(f"Giá từ {table.as_of.isoformat()}, đã quá {stale_after_days} ngày")

    lines: list[CalcLine] = []
    for item in req.items:
        norm = catalog.find_norm(item.surface, item.work, item.norm_code)
        if norm is None:
            raise EstimateError(f"Không tìm thấy định mức cho {item.surface}:{item.work}")
        if not norm.complete:
            raise EstimateError(
                f"Định mức {norm.code} có tài nguyên chưa ánh xạ được (thiếu tiền), chưa dùng được: "
                + "; ".join(i for i in norm.issues if i.startswith("chưa ánh xạ"))
            )
        if not norm.verified:
            warnings.append(f"Định mức {norm.code} chưa đối chiếu văn bản gốc")

        resources: list[ResourceLine] = []
        material_cost = {t: Decimal(0) for t in TIERS}
        machine_cost = {t: Decimal(0) for t in TIERS}
        for r in norm.resources:
            qty = item.quantity * r.coef
            override = item.price_overrides.get(r.id)
            if override:
                unit_price = {t: getattr(override, t) for t in TIERS}
                source = f"Thợ ghi đè: {override.reason}"
            elif r.id in table.prices:
                unit_price = table.prices[r.id]
                source = f"{table.region} {table.period}"
                if r.id in table.provisional:
                    name = catalog.resource_names.get(r.id, r.id)
                    source = f"Giá tạm: {table.provisional[r.id]}"
                    warnings.append(f"Đơn giá tạm '{name}' (chưa có văn bản công bố): {table.provisional[r.id]}")
            else:
                raise EstimateError(f"Thiếu giá cho tài nguyên '{r.id}' ({norm.code})")
            cost = _m3({t: qty * unit_price[t] for t in TIERS})
            if r.kind == "material":
                for t in TIERS:
                    material_cost[t] += getattr(cost, t)
            elif r.kind == "machine":
                for t in TIERS:
                    machine_cost[t] += getattr(cost, t)
            resources.append(
                ResourceLine(
                    id=r.id,
                    kind=r.kind,
                    unit=r.unit,
                    quantity=str(qty.normalize()),
                    unit_price=_m3(unit_price),
                    cost=cost,
                    price_source=source,
                    overridden=override is not None,
                )
            )

        if norm.other_material_pct:
            other = _m3({t: material_cost[t] * norm.other_material_pct / HUNDRED for t in TIERS})
            resources.append(
                ResourceLine(
                    id="other_material",
                    kind="other_material",
                    unit="%",
                    quantity=str(norm.other_material_pct),
                    unit_price=Money3(min=0, median=0, max=0),
                    cost=other,
                    price_source=f"{norm.other_material_pct}% vật liệu chính ({norm.code})",
                )
            )

        if norm.other_machine_pct:
            other_m = _m3({t: machine_cost[t] * norm.other_machine_pct / HUNDRED for t in TIERS})
            resources.append(
                ResourceLine(
                    id="other_machine",
                    kind="other_machine",
                    unit="%",
                    quantity=str(norm.other_machine_pct),
                    unit_price=Money3(min=0, median=0, max=0),
                    cost=other_m,
                    price_source=f"{norm.other_machine_pct}% máy chính ({norm.code})",
                )
            )

        lines.append(
            CalcLine(
                room=item.room,
                surface=item.surface,
                work=item.work,
                norm_code=norm.code,
                norm_name=norm.name,
                label=catalog.work_labels.get(f"{item.surface}:{item.work}", norm.name)
                if catalog.surface_map.get(f"{item.surface}:{item.work}") == norm.code
                else norm.name,
                quantity=str(item.quantity),
                unit=norm.unit,
                resources=resources,
                direct_cost=_add(*(r.cost for r in resources)),
            )
        )

    m = req.markup
    direct = _add(*(line.direct_cost for line in lines))
    overhead = _pct(direct, m.overhead_pct)
    profit = _pct(_add(direct, overhead), m.profit_pct)
    pre_tax = _add(direct, overhead, profit)
    vat = _pct(pre_tax, m.vat_pct)

    return CalcResponse(
        region=table.region,
        period=table.period,
        lines=lines,
        totals=Totals(
            direct=direct,
            overhead=overhead,
            profit=profit,
            pre_tax=pre_tax,
            vat=vat,
            total=_add(pre_tax, vat),
        ),
        markup=m,
        stale_prices=stale,
        warnings=list(dict.fromkeys(warnings)),
    )


ZERO = Money3(min=0, median=0, max=0)


def calculate_delta(req: DeltaRequest, catalog: Catalog, today: date, stale_after_days: int) -> DeltaResponse:
    """Chênh lệch = tổng (đã gồm chung, lãi, VAT) phần thêm − tổng phần bớt, từng mức min/median/max."""
    if not req.add_items and not req.remove_items:
        raise EstimateError("Phát sinh phải có ít nhất 1 hạng mục thêm hoặc bớt")

    def calc(items):
        if not items:
            return None
        return calculate(
            CalcRequest(region=req.region, period=req.period, items=items, markup=req.markup),
            catalog, today, stale_after_days,
        )

    add, remove = calc(req.add_items), calc(req.remove_items)
    a = add.totals.total if add else ZERO
    r = remove.totals.total if remove else ZERO
    delta = Money3(**{t: getattr(a, t) - getattr(r, t) for t in TIERS})
    warnings = list(dict.fromkeys((add.warnings if add else []) + (remove.warnings if remove else [])))
    return DeltaResponse(add=add, remove=remove, delta=delta, warnings=warnings)