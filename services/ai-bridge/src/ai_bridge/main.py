"""C5 [2]: API nội bộ tương thích Chat Completions, chỉ chạy trên loopback."""

from contextlib import asynccontextmanager
from hmac import compare_digest

import uvicorn
from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse

from .codex import CodexPool
from .config import Settings
from .images import IMAGE_MODEL, ImageEdit, ImageRequest
from .openai_types import BridgeError, ChatRequest
from .stream import ChatStream


def _error(exc: BridgeError) -> JSONResponse:
    """C5 [2]: cùng định dạng lỗi cho xác thực, kiểm tra đầu vào và Codex."""
    headers = {}
    if exc.retry_after is not None:
        headers["Retry-After"] = str(exc.retry_after)
    return JSONResponse(status_code=exc.status, headers=headers, content=exc.payload())


def create_app(settings: Settings) -> FastAPI:
    """C5 [2]: dùng chung pool trong vòng đời service."""
    pool = CodexPool(settings)

    @asynccontextmanager
    async def lifespan(_: FastAPI):
        try:
            yield
        finally:
            await pool.close()

    api = FastAPI(title="Handoff AI bridge", openapi_url=None, lifespan=lifespan)

    @api.middleware("http")
    async def authenticate(request: Request, call_next):
        """C5 [2]: từ chối cả khi chưa cấu hình khoá, trước khi đọc body."""
        key = settings.internal_key.encode()
        scheme, _, token = request.headers.get("authorization", "").partition(" ")
        internal = request.headers.get("x-internal-key", "")
        if not key or not (compare_digest(internal.encode(), key)
                           or (scheme.lower() == "bearer" and compare_digest(token.encode(), key))):
            return _error(BridgeError(401, "invalid_api_key", "Khoá nội bộ không hợp lệ"))
        return await call_next(request)

    @api.exception_handler(BridgeError)
    async def bridge_error(_: Request, exc: BridgeError):
        return _error(exc)

    @api.exception_handler(RequestValidationError)
    async def invalid_request(_: Request, exc: RequestValidationError):
        """C5 [2]: chỉ nêu vị trí sai, tránh lặp lại dữ liệu chat trong lỗi."""
        field = ".".join(str(key) for key in exc.errors()[0]["loc"])
        return _error(BridgeError(400, "invalid_request", f"Yêu cầu không hợp lệ tại {field}"))

    @api.get("/health")
    async def health() -> dict:
        """C5 [2]: không chạy Codex để kiểm tra đăng nhập."""
        return pool.health()

    @api.get("/v1/models")
    async def models() -> dict:
        """C5 [2]: công bố model chat và model ảnh của bridge."""
        return {"object": "list", "data": [
            {"id": model, "object": "model", "created": 0, "owned_by": "openai"}
            for model in (settings.ai_bridge_model, IMAGE_MODEL)
        ]}

    @api.post("/v1/chat/completions", response_model=None)
    async def chat(req: ChatRequest) -> dict | ChatStream:
        """C5 [3]: trả JSON hoặc SSE từ cùng model chat đã cấu hình."""
        if req.model != settings.ai_bridge_model:
            raise BridgeError(400, "model_not_found", "Model chat chưa được cấu hình")
        if req.stream:
            return ChatStream(pool, req)
        return await pool.chat(req)

    @api.post("/v1/images/generations")
    async def generate_image(req: ImageRequest) -> dict:
        """C5 [4]: tạo một ảnh PNG từ mô tả."""
        return await pool.image(req)

    @api.post("/v1/images/edits")
    async def edit_image(request: Request) -> dict:
        """C5 [4]: sửa một ảnh do client tải lên hoặc gửi trong JSON."""
        return await pool.image(await ImageEdit.parse_request(request))

    return api


app = create_app(Settings())

if __name__ == "__main__":
    uvicorn.run(app, host="127.0.0.1", port=8004)
