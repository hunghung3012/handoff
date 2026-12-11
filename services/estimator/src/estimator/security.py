from fastapi import Header, HTTPException

from .config import get_settings


async def require_internal_key(x_internal_key: str | None = Header(default=None)) -> None:
    """Chỉ gateway được gọi (ADR-0001). Dev: INTERNAL_KEY rỗng thì bỏ qua."""
    expected = get_settings().internal_key
    if expected and x_internal_key != expected:
        raise HTTPException(status_code=401, detail="invalid internal key")
