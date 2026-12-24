import base64
from datetime import date
from decimal import Decimal
from functools import lru_cache
from typing import Annotated, Literal

from fastapi import Depends, FastAPI, HTTPException, Query, Response
from pydantic import BaseModel

from .admin_prices import PriceImportRequest
from .catalog import REGION_NAMES, Catalog, load_trade_order
from .config import get_settings
from .documents import (
    AcceptanceDoc,
    ContractDoc,
    QuoteDoc,
    ReceiptDoc,
    render_acceptance,
    render_contract,
    render_quote,
    render_receipt,
)
from .engine import EstimateError, calculate, calculate_delta
from .geometry import AreasRequest, AreasResponse, GeometryError, areas
from .market import AnalyzeRequest, AnalyzeResponse, analyze
from .material_import import (
    ApplyRequest,
    ApplyResponse,
    CatalogPrice,
    CategoryRef,
    ImportFileError,
    ParseResult,
    Tables,
    apply_mapping,
    extract_tables,
    parse_template,
    template_xlsx,
)
from .materials import Material, search
from .models import DEFAULT_REGION, CalcRequest, CalcResponse, DeltaRequest, DeltaResponse
from .money import (
    CompareRequest,
    CompareResponse,
    ContractValueRequest,
    ContractValueResponse,
    DeductRequest,
    DeductResponse,
    ProgressRequest,
    ProgressResponse,
    ReconcileRequest,
    ReconcileResponse,
    ScheduleError,
    ScheduleRequest,
    ScheduleResponse,
    compare,
    contract_value,
    deduct,
    overall_progress,
    reconcile,
    schedule,
)
from .schedule import PlanRequest, PlanResponse, ShiftRequest, ShiftResponse, plan, shift
from .security import require_internal_key
from .work_items import list_work_items, work_detail

app = FastAPI(title="Handoff estimator", version="0.1.0")


@lru_cache
def get_catalog() -> Catalog:
    s = get_settings()
    if s.catalog_source == "db":
        from .db import connect

        with connect(s.database_url) as conn:
            return Catalog.from_db(conn, s.catalog_schema)
    return Catalog(s.data_dir)


@app.get("/health")
def health() -> dict:
    catalog = get_catalog()
    return {
        "status": "ok",
        "service": "estimator",
        "catalog": catalog.source,
        "norms": len(catalog.norms),
        "price_tables": len(catalog.price_tables),
    }


@app.post("/quote/calc", response_model=CalcResponse, dependencies=[Depends(require_internal_key)])
def quote_calc(req: CalcRequest) -> CalcResponse:
    try:
        return calculate(req, get_catalog(), date.today(), get_settings().stale_after_days)
    except EstimateError as e:
        raise HTTPException(status_code=422, detail=str(e)) from e


@app.post("/geometry/areas", response_model=AreasResponse, dependencies=[Depends(require_internal_key)])
def geometry_areas(req: AreasRequest) -> AreasResponse:
    """B4/B5: diện tích sàn/trần/tường (trừ cửa) từ số đo đã xác nhận."""
    try:
        return areas(req)
    except GeometryError as e:
        raise HTTPException(status_code=422, detail=str(e)) from e


@app.get("/admin/price-tables", dependencies=[Depends(require_internal_key)])
def admin_price_tables() -> dict:
    """J1: các bảng giá đã nạp (số giá công bố / giá tạm)."""
    from .admin_prices import list_tables
    from .db import connect

    s = _db_settings()
    with connect(s.database_url) as conn:
        return {"items": list_tables(conn, s.catalog_schema)}


@app.post("/admin/price-imports", dependencies=[Depends(require_internal_key)])
def admin_price_import(req: PriceImportRequest) -> dict:
    """J1: nạp PDF công bố giá. apply=false: xem trước (rollback); apply=true: ghi + dựng lại vật liệu C1."""
    from .admin_prices import ImportError_, run_import
    from .catalog_import.run import import_materials, load_config
    from .db import connect, migrate

    s = _db_settings()
    try:
        import pdfplumber  # noqa: F401
    except ImportError as e:
        raise HTTPException(status_code=503, detail="Estimator chưa cài phần đọc PDF: uv sync --extra import") from e
    with connect(s.database_url) as conn:
        migrate(conn, s.catalog_schema)
        try:
            out = run_import(conn, s.catalog_schema, load_config(), req, rebuild_materials=import_materials)
        except ImportError_ as e:
            raise HTTPException(status_code=422, detail=str(e)) from e
    if req.apply:
        get_catalog.cache_clear()  # tính tiền dùng bảng giá mới ngay
    return out


def _db_settings():
    s = get_settings()
    if s.catalog_source != "db" or not s.database_url:
        raise HTTPException(status_code=409, detail="Nạp giá cần CATALOG_SOURCE=db và DATABASE_URL (Postgres)")
    return s


@app.get("/catalog/regions", dependencies=[Depends(require_internal_key)])
def catalog_regions() -> dict:
    """A2: khu vực có bảng giá (thợ chọn khu vực giá mặc định), kèm kỳ giá mới nhất."""
    latest: dict[str, object] = {}
    for t in get_catalog().price_tables:
        cur = latest.get(t.region)
        if cur is None or (t.as_of, t.period) > (cur.as_of, cur.period):
            latest[t.region] = t
    return {"items": [
        {"id": r, "name": REGION_NAMES.get(r, r), "period": t.period, "as_of": t.as_of.isoformat(), "verified": t.verified}
        for r, t in sorted(latest.items())
    ]}


@app.get("/catalog/works", dependencies=[Depends(require_internal_key)])
def catalog_works(region: str = DEFAULT_REGION) -> dict:
    """C2: công việc chọn được cho từng bề mặt (surface_map) + vật liệu chính và giá hiện hành để ghi đè."""
    catalog = get_catalog()
    table = catalog.price_table(region, None)
    items = []
    for key, code in catalog.surface_map.items():
        surface, work = key.split(":", 1)
        norm = catalog.norms.get(code)
        if norm is None:
            continue
        materials = [
            {
                "id": r.id,
                "unit": r.unit,
                "price": (
                    {t: int(table.prices[r.id][t]) for t in ("min", "median", "max")}
                    if table and r.id in table.prices
                    else None
                ),
            }
            for r in norm.resources
            if r.kind == "material"
        ]
        items.append(
            {"surface": surface, "work": work, "norm_code": code,
             "norm_name": catalog.work_labels.get(key, norm.name), "unit": norm.unit,
             "verified": norm.verified, "materials": materials}
        )
    return {"region": region, "period": table.period if table else None, "items": items}


@app.get("/catalog/work-items", dependencies=[Depends(require_internal_key)])
def catalog_work_items(
    region: str = DEFAULT_REGION,
    q: Annotated[str | None, Query(max_length=100)] = None,
    group: str | None = None,
    kind: Literal["new", "repair"] | None = None,
    common: bool = False,
    offset: Annotated[int, Query(ge=0)] = 0,
    limit: Annotated[int, Query(ge=1, le=100)] = 30,
) -> dict:
    """C2 [1.5]: tìm công việc, số lượng theo nhóm và giá trực tiếp một đơn vị."""
    try:
        return list_work_items(get_catalog(), region, q, group, kind, common, offset, limit)
    except EstimateError as e:
        raise HTTPException(status_code=422, detail=str(e)) from e


@app.get("/catalog/work-items/{code}", dependencies=[Depends(require_internal_key)])
def catalog_work_detail(code: str, region: str = DEFAULT_REGION) -> dict:
    """C2 [1.5]: chi tiết hao phí và nguồn từng đơn giá của việc."""
    try:
        detail = work_detail(get_catalog(), region, code.upper())
    except EstimateError as e:
        raise HTTPException(status_code=422, detail=str(e)) from e
    if detail is None:
        raise HTTPException(status_code=404, detail=f"Không tìm thấy công việc '{code}'")
    return detail


def _material_view(catalog: Catalog, m: Material) -> dict:
    cat = catalog.material_categories.get(m.category_id)
    return {
        "id": m.id, "category_id": m.category_id, "category": cat.name if cat else m.category_id,
        "resource_id": cat.resource_id if cat else None, "name": m.name, "brand": m.brand, "spec": m.spec,
        "size_label": m.size_label, "unit": m.unit,
        "unit_price": int(m.unit_price) if m.unit_price is not None else None,
        "selectable": m.unit_price is not None and cat is not None and cat.resource_id is not None,
        "source_unit": m.source_unit, "source_price": int(m.source_price), "conversion": m.conversion,
        "vat_included": m.vat_included, "verified": m.verified, "issues": list(m.issues),
        "source": {"document_id": m.document_id, "page": m.page, "label": catalog.source_label(m)},
        "region": catalog.documents.get(m.document_id or "", {}).get("region"),
    }


@app.get("/catalog/material-categories", dependencies=[Depends(require_internal_key)])
def material_categories(region: str = DEFAULT_REGION) -> dict:
    """C1: nhóm vật liệu + bộ lọc (hãng, kích thước, khoảng giá) + khoảng giá thấp/giữa/cao của tài nguyên."""
    catalog = get_catalog()
    table = catalog.price_table(region, None)
    items = []
    docs = catalog.region_documents(region)
    for c in catalog.material_categories.values():
        ms = [m for m in catalog.materials.values()
              if m.category_id == c.id and (docs is None or m.document_id in docs)]
        prices = [m.unit_price for m in ms if m.unit_price is not None]
        group = table.prices.get(c.resource_id) if table and c.resource_id else None
        items.append({
            "id": c.id, "name": c.name, "unit": c.unit, "resource_id": c.resource_id,
            "resource_name": catalog.resource_names.get(c.resource_id) if c.resource_id else None,
            "count": len(ms), "selectable_count": sum(m.unit_price is not None for m in ms) if c.resource_id else 0,
            "brands": sorted({m.brand for m in ms if m.brand}),
            "sizes": sorted({m.size_label for m in ms if m.size_label}, key=lambda x: (len(x), x)),
            "price": {"min": int(min(prices)), "max": int(max(prices))} if prices else None,
            "group_price": {t: int(group[t]) for t in ("min", "median", "max")} if group else None,
            "keep_unit": c.keep_unit,
        })
    return {"region": region, "period": table.period if table else None, "items": items,
            "document": catalog.published_document(region)}


@app.get("/catalog/materials", dependencies=[Depends(require_internal_key)])
def materials_list(
    region: str = DEFAULT_REGION,
    category: str | None = None,
    q: Annotated[str | None, Query(max_length=100)] = None,
    brand: str | None = None,
    size: str | None = None,
    price_min: Annotated[Decimal | None, Query(alias="min", ge=0)] = None,
    price_max: Annotated[Decimal | None, Query(alias="max", ge=0)] = None,
    resource_id: str | None = None,
    selectable: bool = False,
    offset: Annotated[int, Query(ge=0)] = 0,
    limit: Annotated[int, Query(ge=1, le=100)] = 30,
) -> dict:
    """C1: tìm vật liệu (không dấu), lọc nhóm / hãng / kích thước / khoảng giá; resource_id → chỉ nhóm thay được tài nguyên đó."""
    catalog = get_catalog()
    cats = None
    if resource_id:
        cats = {c.id for c in catalog.material_categories.values() if catalog.matches_category(resource_id, c)}
    found = search(
        list(catalog.materials.values()), q=q, category_id=category, category_ids=cats, brand=brand, size=size,
        price_min=price_min, price_max=price_max, selectable_only=selectable,
        document_ids=catalog.region_documents(region),
    )
    return {"total": len(found), "offset": offset, "items": [_material_view(catalog, m) for m in found[offset:offset + limit]]}


@app.get("/catalog/materials/{material_id}", dependencies=[Depends(require_internal_key)])
def material_detail(material_id: str, region: str = DEFAULT_REGION) -> dict:
    """C1: chi tiết 1 vật liệu + văn bản nguồn + khoảng giá nhóm để so sánh."""
    catalog = get_catalog()
    m = catalog.materials.get(material_id)
    if m is None:
        raise HTTPException(status_code=404, detail=f"Không tìm thấy vật liệu '{material_id}'")
    v = _material_view(catalog, m)
    table = catalog.price_table(region, None)
    rid = v["resource_id"]
    group = table.prices.get(rid) if table and rid else None
    v["group_price"] = {t: int(group[t]) for t in ("min", "median", "max")} if group else None
    v["document"] = catalog.documents.get(m.document_id or "")
    return v


@app.post("/market/analyze", response_model=AnalyzeResponse, dependencies=[Depends(require_internal_key)])
def market_analyze(req: AnalyzeRequest) -> AnalyzeResponse:
    """C8: đọc đơn vị, quy cách từ tên món trên mạng; giá m² ước tính và khoảng giá tham khảo."""
    return analyze(req)


@app.post("/payments/schedule", response_model=ScheduleResponse, dependencies=[Depends(require_internal_key)])
def payments_schedule(req: ScheduleRequest) -> ScheduleResponse:
    """G1: chia giá trị hợp đồng theo % các đợt (đợt cuối nhận phần dư)."""
    try:
        return schedule(req)
    except ScheduleError as e:
        raise HTTPException(status_code=422, detail=str(e)) from e


@app.post("/schedule/plan", response_model=PlanResponse, dependencies=[Depends(require_internal_key)])
def schedule_plan(req: PlanRequest) -> PlanResponse:
    """F1 [5]: xếp lịch từ các dòng dự toán và việc tự thêm."""
    trades = load_trade_order(get_settings().data_dir)
    items = get_catalog().work_items
    try:
        return plan(req, items, trades)
    except ValueError as e:
        raise HTTPException(status_code=422, detail=str(e)) from e
    except OverflowError as e:
        raise HTTPException(status_code=422, detail="Lịch vượt quá giới hạn ngày") from e


@app.post("/schedule/shift", response_model=ShiftResponse, dependencies=[Depends(require_internal_key)])
def schedule_shift(req: ShiftRequest) -> ShiftResponse:
    """F1 [5]: tính ngày mới của các việc cần dời theo."""
    try:
        return shift(req)
    except OverflowError as e:
        raise HTTPException(status_code=422, detail="Lịch vượt quá giới hạn ngày") from e


@app.post("/progress/overall", response_model=ProgressResponse, dependencies=[Depends(require_internal_key)])
def progress_overall(req: ProgressRequest) -> ProgressResponse:
    """F1: % hoàn thành chung, trọng số theo giá trị hạng mục."""
    return overall_progress(req)


@app.post("/contract/value", response_model=ContractValueResponse, dependencies=[Depends(require_internal_key)])
def contract_value_endpoint(req: ContractValueRequest) -> ContractValueResponse:
    """F3: giá trị hợp đồng = giá trị ký + Σ phát sinh đã duyệt."""
    return contract_value(req)

@app.post("/estimates/compare", response_model=CompareResponse, dependencies=[Depends(require_internal_key)])
def estimates_compare(req: CompareRequest) -> CompareResponse:
    """C4: so các phương án (dự toán) theo từng dòng + tổng, chênh so với phương án đầu."""
    try:
        return compare(req)
    except ScheduleError as e:
        raise HTTPException(status_code=422, detail=str(e)) from e


@app.post("/payments/deduct", response_model=DeductResponse, dependencies=[Depends(require_internal_key)])
def payments_deduct(req: DeductRequest) -> DeductResponse:
    """F3: trừ phát sinh giảm vào các đợt chưa trả (thứ tự do gateway đưa), mỗi đợt không âm."""
    try:
        return deduct(req)
    except ScheduleError as e:
        raise HTTPException(status_code=422, detail=str(e)) from e


@app.post("/payments/reconcile", response_model=ReconcileResponse, dependencies=[Depends(require_internal_key)])
def payments_reconcile(req: ReconcileRequest) -> ReconcileResponse:
    """G4: đối soát chuyển khoản: tổng đã nhận so với số yêu cầu (thiếu / đủ / thừa)."""
    try:
        return reconcile(req)
    except ScheduleError as e:
        raise HTTPException(status_code=422, detail=str(e)) from e


@app.post("/quote/delta", response_model=DeltaResponse, dependencies=[Depends(require_internal_key)])
def quote_delta(req: DeltaRequest) -> DeltaResponse:
    """F3: chênh lệch tiền của phát sinh (thêm − bớt), cùng công thức /quote/calc."""
    try:
        return calculate_delta(req, get_catalog(), date.today(), get_settings().stale_after_days)
    except EstimateError as e:
        raise HTTPException(status_code=422, detail=str(e)) from e

@app.post("/documents/quote", dependencies=[Depends(require_internal_key)])
def document_quote(d: QuoteDoc) -> Response:
    """E3/E6: PDF báo giá."""
    return Response(render_quote(d), media_type="application/pdf")


@app.post("/documents/contract", dependencies=[Depends(require_internal_key)])
def document_contract(d: ContractDoc) -> Response:
    """E6: PDF hợp đồng (báo giá đã duyệt + lịch đợt thanh toán + phát sinh)."""
    return Response(render_contract(d), media_type="application/pdf")


@app.post("/documents/acceptance", dependencies=[Depends(require_internal_key)])
def document_acceptance(d: AcceptanceDoc) -> Response:
    """H2: PDF biên bản nghiệm thu, bàn giao."""
    return Response(render_acceptance(d), media_type="application/pdf")

@app.post("/documents/receipt", dependencies=[Depends(require_internal_key)])
def document_receipt(d: ReceiptDoc) -> Response:
    """G4: PDF biên nhận chuyển khoản (dữ liệu giao dịch SePay)."""
    return Response(render_receipt(d), media_type="application/pdf")


# ----------------------------------------------------------------------------- C1 nhập vật liệu (số 13)
class ImportFile(BaseModel):
    filename: str
    file_b64: str
    region: str = DEFAULT_REGION


def _import_categories() -> list[CategoryRef]:
    # C1 [3.1]: nhóm giữ đơn vị công bố không có đơn vị cố định → không nhận nhập hàng loạt.
    return [CategoryRef(id=c.id, name=c.name, unit=c.unit)
            for c in get_catalog().material_categories.values() if not c.keep_unit]


def _decode(f: ImportFile) -> bytes:
    try:
        return base64.b64decode(f.file_b64, validate=True)
    except ValueError as e:
        raise HTTPException(status_code=422, detail="file_b64 không phải base64") from e


@app.get("/materials/import/template", dependencies=[Depends(require_internal_key)])
def material_import_template() -> Response:
    """File Excel mẫu nhập vật liệu (tiêu đề cột cố định + sheet nhóm vật liệu)."""
    return Response(template_xlsx(_import_categories()),
                    media_type="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")


@app.post("/materials/import/parse", response_model=ParseResult, dependencies=[Depends(require_internal_key)])
def material_import_parse(f: ImportFile) -> ParseResult:
    """Nhập theo mẫu: đọc + kiểm từng dòng; có lỗi thì trả lỗi theo dòng / cột, không trả dòng nào."""
    try:
        return parse_template(f.filename, _decode(f), _import_categories())
    except ImportFileError as e:
        raise HTTPException(status_code=422, detail=str(e)) from e


@app.post("/materials/import/extract", response_model=Tables, dependencies=[Depends(require_internal_key)])
def material_import_extract(f: ImportFile) -> Tables:
    """Nhập qua AI: đọc nguyên các bảng trong file thành ô chữ (AI ghép cột ở service assistant)."""
    try:
        return extract_tables(f.filename, _decode(f))
    except ImportFileError as e:
        raise HTTPException(status_code=422, detail=str(e)) from e


@app.post("/materials/import/apply", response_model=ApplyResponse, dependencies=[Depends(require_internal_key)])
def material_import_apply(req: ApplyRequest, region: str = DEFAULT_REGION) -> ApplyResponse:
    """Nhập qua AI: dựng bảng từ file theo cách ghép cột AI đưa + kiểm nguồn từng giá (file / người dùng / Sở XD)."""
    catalog = get_catalog()
    ids = {p.catalog_material_id for p in req.patches if p.catalog_material_id}
    prices = {}
    for mid in ids:
        m = catalog.materials.get(mid)
        if m is not None:
            prices[mid] = CatalogPrice(id=m.id, category_id=m.category_id, name=m.name,
                                       unit_price=int(m.unit_price) if m.unit_price is not None else None)
    return apply_mapping(req, _import_categories(), prices)
