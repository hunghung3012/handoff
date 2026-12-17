import logging

from fastapi import Depends, FastAPI, Header, HTTPException, Request
from fastapi.responses import FileResponse, JSONResponse

from .config import get_settings
from .measure import MeasureError, get_measurer
from .models import (
    MeasureRequest,
    MeasureResponse,
    RetextureRequest,
    RetextureResponse,
    TextureList,
    WallConditionRequest,
    WallConditionResponse,
)
from .pipeline.errors import ModelUnavailable
from .retexture import RetextureError, get_retexturer
from .textures import TextureLibrary, get_library
from .wall_condition import get_wall_assessor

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
    st = get_settings()
    return {
        "status": "ok",
        "service": "vision",
        "measurer": st.measurer,
        "retexturer": st.retexturer_kind,
        "wall_assessor": st.wall_assessor,
    }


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


def library() -> TextureLibrary:
    return get_library(get_settings().textures_dir)


@app.get("/textures", response_model=TextureList, dependencies=[Depends(require_internal_key)])
def textures() -> TextureList:
    return TextureList(items=library().all())


@app.get("/textures/{texture_id}/image", dependencies=[Depends(require_internal_key)])
def texture_image(texture_id: str) -> FileResponse:
    lib = library()
    t = lib.get(texture_id)
    if t is None:
        raise HTTPException(status_code=404, detail=f"Không có mẫu bề mặt '{texture_id}'")
    return FileResponse(lib.image_path(t), headers={"cache-control": "public, max-age=86400"})


@app.post("/retexture", response_model=RetextureResponse, dependencies=[Depends(require_internal_key)])
def retexture(req: RetextureRequest) -> RetextureResponse:
    """C3: dán mẫu bề mặt lên 1 ảnh phòng. Chậm như /measure lần đầu (MoGe), cùng ảnh lần sau dùng cache."""
    try:
        return get_retexturer(get_settings().retexturer_kind, library()).retexture(req)
    except (RetextureError, MeasureError) as e:
        raise HTTPException(status_code=422, detail=str(e)) from e
    except ModelUnavailable as e:
        log.error("%s", e)
        raise HTTPException(status_code=503, detail="Dịch vụ xem trước chưa sẵn sàng (chưa nạp được model). Thử lại sau.") from e
    except NotImplementedError as e:
        raise HTTPException(status_code=501, detail=str(e)) from e


@app.post("/wall-condition", response_model=WallConditionResponse, dependencies=[Depends(require_internal_key)])
def wall_condition(req: WallConditionRequest) -> WallConditionResponse:
    """B6: gợi ý tình trạng tường từ 1 ảnh (ViT-B/16, CPU ~0,3 s/ô). Thợ xác nhận trước khi dùng."""
    try:
        return get_wall_assessor(get_settings().wall_assessor).assess(req)
    except MeasureError as e:  # WallConditionError là MeasureError: ảnh hỏng / không tải được
        raise HTTPException(status_code=422, detail=str(e)) from e
    except ModelUnavailable as e:
        log.error("%s", e)
        raise HTTPException(status_code=503, detail=f"Model đánh giá tường chưa sẵn sàng: {e}") from e
    except NotImplementedError as e:
        raise HTTPException(status_code=501, detail=str(e)) from e
