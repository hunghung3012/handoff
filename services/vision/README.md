# vision

Đo phòng (MoGe-2) và retexture. Hiện `/measure` chạy chế độ `mock`.
Cách port code thật từ `D:\DATN\room_measure`: [docs/03-services/vision.md](../../docs/03-services/vision.md).

```bash
uv sync
uv run uvicorn vision.main:app --reload --port 8002
uv run pytest
```
