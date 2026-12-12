import logging

from fastapi import Depends, FastAPI, Header, HTTPException, Request
from fastapi.responses import JSONResponse

from .config import get_settings
from .measure import MeasureError, get_measurer
from .models import MeasureRequest, MeasureResponse
from .pipeline.errors import ModelUnavailable

app = FastAPI(title="Handoff vision", version="0.1.0")
log = logging.getLogger("vision")


@app.exception_handler(Exception)
async def unexpected(_: Request, e: Exception) -> JSONResponse:
    """Lỗi không lường trước: ghi traceback, trả 500 có thông điệp (không để gateway chỉ thấy "500")."""
    log.exception("Lỗi không mong muốn khi xử lý request")
    return JSONResponse(status_code=500, content={"detail": f"Lỗi xử lý ảnh không mong muốn ({type(e).__name__})"})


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
    except ModelUnavailable as e:
        log.error("%s", e)
        raise HTTPException(status_code=503, detail="Dịch vụ đo chưa sẵn sàng (chưa nạp được model). Thử lại sau.") from e
    except NotImplementedError as e:
        raise HTTPException(status_code=501, detail=str(e)) from e
