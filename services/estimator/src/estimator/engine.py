"""Công thức dự toán. Xem docs/03-services/estimator.md. Mọi số là Decimal, ra ngoài là số nguyên đồng."""

from datetime import date
from decimal import ROUND_HALF_UP, Decimal

from .catalog import REGION_NAMES, Catalog, Norm, NormResource
from .materials import parse_size, unit_of
from .models import (
    CalcItem,
    CalcLine,
    CalcRequest,
    CalcResponse,
    ChosenMaterial,
    CuttingInfo,
    DeltaRequest,
    DeltaResponse,
    EstimatedResource,
    MaterialChoice,
    Money3,
    ResourceLine,
    Totals,
)
from .tiling import cutting_plan

TIERS = ("min", "median", "max")
HUNDRED = Decimal(100)
SOURCE_LABELS = {
    "borrowed": "Mượn giá", "nearest": "Cỡ gần nhất", "computed": "Tính ra",
    "reference": "Tham khảo tỉnh khác", "estimated": "Ước tính", "provisional": "Đơn giá tạm",
}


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


def _choose_material(
    catalog: Catalog, item: CalcItem, norm: Norm, r: NormResource, choice: MaterialChoice
) -> tuple[Decimal, ChosenMaterial]:
    """C2 [1.4]: kiểm nhóm của tài nguyên và đơn vị trước khi thay giá."""
    rname = catalog.resource_names.get(r.id, r.id)
    where = f"'{rname}' của hạng mục {item.room} – {item.surface}:{item.work} ({norm.code})"
    if choice.material_id:
        m = catalog.materials.get(choice.material_id)
        if m is None:
            raise EstimateError(f"Không tìm thấy vật liệu '{choice.material_id}' (catalog có thể đã nhập lại, chọn lại)")
        cat = catalog.material_categories.get(m.category_id)
        if cat is None or not catalog.matches_category(r.id, cat):
            group = cat.name if cat else m.category_id
            raise EstimateError(f"'{m.name}' thuộc nhóm '{group}', không dùng cho {where}")
        if m.unit_price is None:
            raise EstimateError(f"'{m.name}' chưa quy đổi được giá sang {r.unit} ({m.conversion}), chọn sản phẩm khác")
        if unit_of(m.unit) != unit_of(r.unit):
            raise EstimateError(f"'{m.name}' tính theo {m.unit}, định mức cần {r.unit}")
        return m.unit_price, ChosenMaterial(
            id=m.id, name=m.name, brand=m.brand, spec=m.spec, size_label=m.size_label, category=cat.name,
            custom=False, source=catalog.source_label(m), conversion=m.conversion, vat_included=m.vat_included,
            verified=m.verified, issues=list(m.issues), unit_price=to_vnd(m.unit_price),
        )
    c = choice.custom
    assert c is not None
    cat = catalog.material_categories.get(c.category_id)
    if cat is None or not catalog.matches_category(r.id, cat):
        group = cat.name if cat else c.category_id
        raise EstimateError(f"Vật liệu tự nhập '{c.name}' thuộc nhóm '{group}', không dùng cho {where}")
    if unit_of(c.unit) != unit_of(r.unit):
        raise EstimateError(f"Vật liệu tự nhập '{c.name}' tính theo {c.unit}, định mức cần {r.unit}")
    return c.unit_price, ChosenMaterial(
        id=c.id, name=c.name, brand=c.brand, spec=c.spec, category=cat.name, custom=True,
        source="Giá thợ nhập" + (f": {c.note}" if c.note else ""), conversion=f"Thợ nhập {to_vnd(c.unit_price):,} đ/{c.unit}".replace(",", "."),
        vat_included=False, verified=False, issues=["Giá do thợ nhập, chưa đối chiếu công bố"],
        unit_price=to_vnd(c.unit_price),
    )


def _tile_plan(item: CalcItem, r: NormResource, chosen: ChosenMaterial):
    """D3: gạch lát sàn đã chọn có kích thước viên + phòng có kích thước → sơ đồ cắt; không đủ dữ liệu → None."""
    if item.surface != "floor" or item.room_dims is None or r.kind != "material" or unit_of(r.unit) != "m2":
        return None
    size = parse_size(chosen.size_label, chosen.spec, chosen.name)
    if size is None or size.t is not None:  # tấm có độ dày (thạch cao…) không phải viên lát
        return None
    return cutting_plan(item.room_dims.length_m, item.room_dims.width_m, size)


def _price_summary(lines: list[CalcLine], catalog: Catalog) -> tuple[list[str], list[EstimatedResource]]:
    """C2 [1.4]: đếm từng mã một lần, giữ các nhãn việc còn dùng giá ước tính."""
    groups: dict[str, dict[str, str]] = {}
    estimated: dict[str, EstimatedResource] = {}
    for line in lines:
        for r in line.resources:
            if r.kind in ("other_material", "other_machine") or r.price_basis not in SOURCE_LABELS:
                continue
            name = catalog.resource_names.get(r.id, r.id)
            groups.setdefault(r.price_basis, {})[r.id] = name
            if r.price_basis == "estimated":
                if r.id not in estimated:
                    estimated[r.id] = EstimatedResource(
                        id=r.id, name=name, lines=[], unit=r.unit, unit_price=r.unit_price.median,
                    )
                if line.label not in estimated[r.id].lines:
                    estimated[r.id].lines.append(line.label)
    warnings = []
    for basis, resources in groups.items():
        names = ", ".join(list(resources.values())[:5])
        suffix = "…" if len(resources) > 5 else ""
        warnings.append(f"{SOURCE_LABELS[basis]} ({len(resources)} vật tư): {names}{suffix}")
    return warnings, list(estimated.values())


def calculate(req: CalcRequest, catalog: Catalog, today: date, stale_after_days: int) -> CalcResponse:
    """C2 [1.4]: tính theo định mức và trả nguồn của từng giá thực dùng."""
    result, _ = _calculate(req, catalog, today, stale_after_days)
    return result


def _calculate(req: CalcRequest, catalog: Catalog, today: date, stale_after_days: int) -> tuple[CalcResponse, list[str]]:
    """C2 [1.4]: giữ riêng cảnh báo ngoài nguồn giá để có thể gộp hai phía phát sinh."""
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

        materials_in_norm = {r.id for r in norm.resources if r.kind == "material"}
        unknown = item.price_overrides.keys() - {r.id for r in norm.resources}
        if unknown:
            raise EstimateError(f"Không thể ghi đè tài nguyên ngoài định mức {norm.code}: {', '.join(sorted(unknown))}")
        for rid in item.materials:
            if rid not in materials_in_norm:
                name = catalog.resource_names.get(rid, rid)
                raise EstimateError(f"Hạng mục {item.surface}:{item.work} ({norm.code}) không dùng vật liệu '{name}'")
            if rid in item.price_overrides:
                raise EstimateError(f"'{rid}': chỉ chọn vật liệu HOẶC ghi đè giá, không cả hai")

        resources: list[ResourceLine] = []
        material_cost = {t: Decimal(0) for t in TIERS}
        machine_cost = {t: Decimal(0) for t in TIERS}
        for r in norm.resources:
            qty = item.quantity * r.coef
            override = item.price_overrides.get(r.id)
            chosen: ChosenMaterial | None = None
            cutting: CuttingInfo | None = None
            borrowed_from = note = None
            if (choice := item.materials.get(r.id)) is not None:
                price, chosen = _choose_material(catalog, item, norm, r, choice)
                if (plan := _tile_plan(item, r, chosen)) is not None:
                    cutting = CuttingInfo(
                        tiles=plan.tiles, tile_label=plan.tile_label, full_tiles=plan.full_tiles, cut_tiles=plan.cut_tiles,
                        purchased_m2=str(plan.purchased_m2.normalize()), waste_pct=str(plan.waste_pct),
                        norm_quantity=str(qty.normalize()), note=plan.note(),
                    )
                    qty = plan.purchased_m2
                unit_price = {t: price for t in TIERS}
                source = chosen.source
                basis = "contractor" if chosen.custom else "catalog"
                note = choice.custom.note if choice.custom else chosen.conversion
                if (group := table.prices.get(r.id)) is not None:
                    chosen.group_unit_price = _m3(group)
                    chosen.diff_vs_median = to_vnd(qty * (price - group["median"]))
                if not chosen.verified:
                    warnings.append(f"Vật liệu '{chosen.name}' chưa kiểm chứng: {'; '.join(chosen.issues)}")
            elif override:
                unit_price = {t: getattr(override, t) for t in TIERS}
                source = f"Thợ ghi đè: {override.reason}"
                basis, note = "contractor", override.reason
            elif r.id in table.prices:
                unit_price = table.prices[r.id]
                origin = table.origins.get(r.id)
                basis = origin.basis if origin else ("published" if table.verified else "provisional")
                note = origin.note if origin else table.source
                if origin and origin.borrowed_from:
                    borrowed_from = REGION_NAMES.get(origin.borrowed_from, origin.borrowed_from)
                if r.id in table.provisional:
                    basis, note = "provisional", table.provisional[r.id]
                city = REGION_NAMES.get(table.region, table.region)
                period = origin.period if origin else table.period
                label = SOURCE_LABELS.get(basis, "Sở XD") if origin or table.verified else "Giá mẫu"
                if borrowed_from:
                    label += f" {borrowed_from}"
                source = f"{label} · {city} {period}"
                if origin and origin.doc_no:
                    source += f" · {origin.doc_no}"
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
                    price_basis=basis,
                    borrowed_from=borrowed_from,
                    price_note=note,
                    overridden=override is not None,
                    material=chosen,
                    cutting=cutting,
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
                    price_basis="computed",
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
                    price_basis="computed",
                )
            )

        lines.append(
            CalcLine(
                room=item.room,
                surface=item.surface,
                work=item.work,
                norm_code=norm.code,
                norm_name=norm.name,
                label=catalog.work_label(item.surface, norm),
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

    price_warnings, estimated = _price_summary(lines, catalog)
    result = CalcResponse(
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
        warnings=list(dict.fromkeys(warnings)) + price_warnings,
        estimated_resources=estimated,
    )
    return result, warnings


ZERO = Money3(min=0, median=0, max=0)


def calculate_delta(req: DeltaRequest, catalog: Catalog, today: date, stale_after_days: int) -> DeltaResponse:
    """C2 [1.4]: tính chênh từng mức và gộp cảnh báo giá theo cả phần thêm lẫn phần bớt."""
    if not req.add_items and not req.remove_items:
        raise EstimateError("Phát sinh phải có ít nhất 1 hạng mục thêm hoặc bớt")

    warnings = []
    lines = []

    def calc(items):
        if not items:
            return None
        result, other_warnings = _calculate(
            CalcRequest(region=req.region, period=req.period, items=items, markup=req.markup),
            catalog, today, stale_after_days,
        )
        warnings.extend(other_warnings)
        lines.extend(result.lines)
        return result

    add, remove = calc(req.add_items), calc(req.remove_items)
    a = add.totals.total if add else ZERO
    r = remove.totals.total if remove else ZERO
    delta = Money3(**{t: getattr(a, t) - getattr(r, t) for t in TIERS})
    price_warnings, _ = _price_summary(lines, catalog)
    return DeltaResponse(add=add, remove=remove, delta=delta,
                         warnings=list(dict.fromkeys(warnings)) + price_warnings)
