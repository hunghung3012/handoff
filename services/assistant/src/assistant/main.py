import logging
from pathlib import Path

from fastapi import Depends, FastAPI, Header, HTTPException, Request
from fastapi.responses import JSONResponse, StreamingResponse

from .agent import AgentError, MaterialAdvisor
from .catalog import CatalogClient, CatalogError
from .config import get_settings
from .image_table import ImageTables, ReadImageRequest, read_image_table
from .images import ImageGenError, create_image_generator
from .import_agent import ImportChatRequest, ImportChatResponse, MaterialImporter
from .llm.base import LLMError
from .llm.factory import codex_found, create_provider, is_configured
from .models import (
    ChatRequest,
    ChatResponse,
    EditDecision,
    EditRequest,
    ImageRequest,
    ImageResponse,
    RoomInspection,
    RoomInspectRequest,
)
from .prompts import get_library, room_prompts
from .room_retexture import classify_edit, inspect_room
from .stream import ndjson_lines

app = FastAPI(title="Handoff assistant", version="0.1.0")
log = logging.getLogger("assistant")
_provider = None


@app.exception_handler(Exception)
async def unexpected(_: Request, e: Exception) -> JSONResponse:
    log.exception("Lỗi không mong muốn")
    return JSONResponse(status_code=500, content={"detail": f"Lỗi trợ lý không mong muốn ({type(e).__name__})"})


async def require_internal_key(x_internal_key: str | None = Header(default=None)) -> None:
    expected = get_settings().internal_key
    if expected and x_internal_key != expected:
        raise HTTPException(status_code=401, detail="invalid internal key")


def provider():
    global _provider
    if _provider is None:
        _provider = create_provider(get_settings())
    return _provider


def advisor(region: str) -> MaterialAdvisor:
    s = get_settings()
    return MaterialAdvisor(provider(), get_library(s.prompts_dir),
                           CatalogClient(s.estimator_url, s.internal_key, region), s.max_tool_steps)


@app.get("/health")
def health() -> dict:
    """C5 [5]: báo cấu hình chính và dự phòng, không khởi tạo provider hay gọi model."""
    s = get_settings()
    use_codex = s.llm_provider == "codex"
    found = codex_found(s) if use_codex else None
    result = {
        "status": "ok", "service": "assistant", "provider": s.llm_provider,
        "model": s.codex_model if use_codex else s.llm_model,
        "prompts": get_library(s.prompts_dir).version,
        "import_prompts": get_library(s.import_prompts_dir).version,
        "configured": is_configured(s, found=found),
        "fallback": None,
    }
    if use_codex:
        result["codex"] = {"found": found, "model": s.codex_model, "effort": s.codex_reasoning_effort}
        if s.llm_fallback_provider == "gateway":
            result["fallback"] = {"provider": s.llm_fallback_provider, "model": s.llm_fallback_model}
    return result


@app.post("/chat", response_model=ChatResponse, dependencies=[Depends(require_internal_key)])
def chat(req: ChatRequest) -> ChatResponse:
    try:
        return advisor(req.context.region).chat(req)
    except AgentError as e:
        raise HTTPException(status_code=422, detail=str(e)) from e
    except (LLMError, CatalogError) as e:
        log.error("%s", e)
        raise HTTPException(status_code=503, detail=f"Trợ lý AI tạm thời không trả lời được: {e}") from e


def _ndjson(lines) -> StreamingResponse:
    """C5 [3]: luồng NDJSON không bị proxy gom (X-Accel-Buffering: no)."""
    return StreamingResponse(lines, media_type="application/x-ndjson",
                             headers={"X-Accel-Buffering": "no", "Cache-Control": "no-cache"})


@app.post("/chat/stream", dependencies=[Depends(require_internal_key)])
def chat_stream(req: ChatRequest) -> StreamingResponse:
    """C5 [3]: như /chat nhưng trả dần sự kiện tiến trình (NDJSON); dòng cuối là final (ChatResponse) hoặc error."""
    return _ndjson(ndjson_lines(lambda emit: advisor(req.context.region).chat(req, emit)))


@app.post("/images/inspect", dependencies=[Depends(require_internal_key)])
def inspect_image(req: RoomInspectRequest) -> RoomInspection:
    """C5 [3]: nhận diện phòng qua provider chat trước khi chọn tuỳ chọn."""
    try:
        req.room_photo.decoded()
    except ValueError as exc:
        raise HTTPException(status_code=422, detail="Dữ liệu ảnh phòng không hợp lệ.") from exc
    try:
        room = inspect_room(provider(), room_prompts(Path(get_settings().prompts_dir)), req.room_photo)
    except LLMError as exc:
        raise HTTPException(status_code=503, detail="Chưa đọc được ảnh phòng. Vui lòng thử lại.") from exc
    if not room.is_room:
        raise HTTPException(status_code=422, detail="Ảnh không phải ảnh phòng")
    return room


@app.post("/images/edit-request", dependencies=[Depends(require_internal_key)])
def edit_request(req: EditRequest) -> EditDecision:
    """C5 [3b]: chỉ trả đề nghị để thợ xác nhận, không tự tạo ảnh."""
    try:
        return classify_edit(provider, room_prompts(Path(get_settings().prompts_dir)), req)
    except LLMError as exc:
        raise HTTPException(status_code=503, detail="Chưa phân tích được yêu cầu chỉnh ảnh.") from exc


@app.post("/images/generate", response_model=ImageResponse, dependencies=[Depends(require_internal_key)])
def generate_image(req: ImageRequest) -> ImageResponse:
    """C5 [3]: giữ luồng placeholder cũ, từ chối kết quả kiểm tra ngoài phạm vi."""
    if not req.proposal:
        raise HTTPException(status_code=422, detail="Chưa có vật liệu nào để minh hoạ")
    s = get_settings()
    try:
        return create_image_generator(s.image_generator, s).generate(req)
    except ImageGenError as exc:
        status = {"unavailable": 503, "timeout": 504, "rejected": 422}[exc.code]
        raise HTTPException(status_code=status, detail=str(exc)) from exc


@app.post("/material-import/chat", response_model=ImportChatResponse, dependencies=[Depends(require_internal_key)])
def material_import_chat(req: ImportChatRequest) -> ImportChatResponse:
    """C1 (số 13): nhập vật liệu qua AI. 1 lượt: đọc file + trạng thái → cách ghép cột / ô sửa / câu hỏi."""
    s = get_settings()
    importer = MaterialImporter(provider(), get_library(s.import_prompts_dir),
                                CatalogClient(s.estimator_url, s.internal_key, req.region), s.max_tool_steps)
    try:
        return importer.chat(req)
    except (LLMError, CatalogError) as e:
        log.error("%s", e)
        raise HTTPException(status_code=503, detail=f"Trợ lý AI tạm thời không trả lời được: {e}") from e


@app.post("/material-import/chat/stream", dependencies=[Depends(require_internal_key)])
def material_import_chat_stream(req: ImportChatRequest) -> StreamingResponse:
    """C5 [8]: như /material-import/chat nhưng trả dần sự kiện tiến trình (NDJSON); dòng cuối final hoặc error."""
    s = get_settings()

    def work(emit):
        importer = MaterialImporter(provider(), get_library(s.import_prompts_dir),
                                    CatalogClient(s.estimator_url, s.internal_key, req.region), s.max_tool_steps)
        return importer.chat(req, emit)

    return _ndjson(ndjson_lines(work))


@app.post("/material-import/read-image", response_model=ImageTables, dependencies=[Depends(require_internal_key)])
def material_import_read_image(req: ReadImageRequest) -> ImageTables:
    """C6 [5b]: ảnh chụp bảng giá giấy → bảng nháp (cùng dạng document của estimator), ô không chắc ở `uncertain`."""
    try:
        return read_image_table(provider(), req)
    except LLMError as e:
        log.error("%s", e)
        raise HTTPException(status_code=503, detail=f"Trợ lý AI tạm thời không đọc được ảnh: {e}") from e
