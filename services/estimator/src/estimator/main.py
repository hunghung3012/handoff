from datetime import date
from functools import lru_cache

from fastapi import Depends, FastAPI, HTTPException

from .catalog import Catalog
from .config import get_settings
from .engine import EstimateError, calculate
from .geometry import AreasRequest, AreasResponse, GeometryError, areas
from .models import CalcRequest, CalcResponse
from .security import require_internal_key

app = FastAPI(title="Handoff estimator", version="0.1.0")


@lru_cache
def get_catalog() -> Catalog:
    return Catalog(get_settings().data_dir)


@app.get("/health")
def health() -> dict:
    catalog = get_catalog()
    return {
        "status": "ok",
        "service": "estimator",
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
