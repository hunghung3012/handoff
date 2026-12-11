from fastapi import Depends, FastAPI, Header, HTTPException

from .config import get_settings
from .measure import MeasureError, get_measurer
from .models import MeasureRequest, MeasureResponse

app = FastAPI(title="Handoff vision", version="0.1.0")


async def require_internal_key(x_internal_key: str | None = Header(default=None)) -> None:
    expected = get_settings().internal_key
    if expected and x_internal_key != expected:
        raise HTTPException(status_code=401, detail="invalid internal key")


@app.get("/health")
def health() -> dict:
    return {"status": "ok", "service": "vision", "measurer": get_settings().measurer}


@app.post("/measure", response_model=MeasureResponse, dependencies=[Depends(require_internal_key)])
def measure(req: MeasureRequest) -> MeasureResponse:
    try:
        return get_measurer(get_settings().measurer).measure(req)
    except MeasureError as e:
        raise HTTPException(status_code=422, detail=str(e)) from e
    except NotImplementedError as e:
        raise HTTPException(status_code=501, detail=str(e)) from e
