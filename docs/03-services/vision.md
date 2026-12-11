# services/vision (Python)

Đo phòng và retexture. Hiện là **khung**: `/measure` trả kết quả giả lập (`mode=mock`) để app và gateway làm trước.

Chạy: `uv run uvicorn vision.main:app --reload --port 8002`. Test: `uv run pytest`.

## Port code đo phòng thật
Code gốc ở `D:\DATN\room_measure` (measure.py, retexture.py, eval_pairs.py, server.py).
1. Copy `measure.py`, `retexture.py` vào `src/vision/pipeline/`.
2. Thêm dependency nặng vào nhóm `ml` trong `pyproject.toml`: `uv sync --extra ml`.
3. Thay `MockMeasurer` bằng `MoGeMeasurer` trong `src/vision/measure.py` (cùng interface `Measurer`).
4. Model MoGe-2 chạy trên máy có GPU hoặc CPU; cloud không tải được HuggingFace thì để cache local.

## Giao thức chụp (đã chốt)
2 ảnh vuông góc (mỗi ảnh nhìn 1 bức tường khác), 0.5x, cầm dọc. Thang đo: marker ArUco A4 (DICT_4X4_50, 150 mm) hoặc 1 cạnh đo thước. Không có thang đo thì MoGe vitl lệch +5–7%.

## API
- `GET /health`
- `POST /measure`: `{ photos: [url, url], scale: {marker_mm?: 150, known_length_m?: 2.73} }` → `{ length_m, width_m, height_m, error_pct, mode }`
- (sau) `POST /retexture`
