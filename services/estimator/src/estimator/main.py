from datetime import date
from functools import lru_cache

from fastapi import Depends, FastAPI, HTTPException, Response

from .catalog import Catalog
from .config import get_settings
from .documents import (
    AcceptanceDoc,
    ContractDoc,
    QuoteDoc,
    render_acceptance,
    render_contract,
    render_quote,
)
from .engine import EstimateError, calculate, calculate_delta
from .geometry import AreasRequest, AreasResponse, GeometryError, areas
from .models import CalcRequest, CalcResponse, DeltaRequest, DeltaResponse
from .money import (
    ContractValueRequest,
    ContractValueResponse,
    ProgressRequest,
    ProgressResponse,
    ScheduleError,
    ScheduleRequest,
    ScheduleResponse,
    contract_value,
    overall_progress,
    schedule,
)
from .security import require_internal_key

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


@app.get("/catalog/works", dependencies=[Depends(require_internal_key)])
def catalog_works(region: str = "ha-noi") -> dict:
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


@app.post("/payments/schedule", response_model=ScheduleResponse, dependencies=[Depends(require_internal_key)])
def payments_schedule(req: ScheduleRequest) -> ScheduleResponse:
    """G1: chia giá trị hợp đồng theo % các đợt (đợt cuối nhận phần dư)."""
    try:
        return schedule(req)
    except ScheduleError as e:
        raise HTTPException(status_code=422, detail=str(e)) from e


@app.post("/progress/overall", response_model=ProgressResponse, dependencies=[Depends(require_internal_key)])
def progress_overall(req: ProgressRequest) -> ProgressResponse:
    """F1: % hoàn thành chung, trọng số theo giá trị hạng mục."""
    return overall_progress(req)


@app.post("/contract/value", response_model=ContractValueResponse, dependencies=[Depends(require_internal_key)])
def contract_value_endpoint(req: ContractValueRequest) -> ContractValueResponse:
    """F3: giá trị hợp đồng = giá trị ký + Σ phát sinh đã duyệt."""
    return contract_value(req)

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