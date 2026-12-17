# services/vision (Python)

Đo phòng từ 2 ảnh bằng MoGe-2 và xem trước vật liệu trên ảnh phòng (retexture, C3).

Chạy: `uv run uvicorn vision.main:app --port 8002`. Test: `uv run pytest` (`-m slow -s` để chỉ chạy test đo thật).

## Hai chế độ (`MEASURER` trong `.env`)
| | `mock` (mặc định, CI) | `moge` (máy thật) |
|---|---|---|
| Cài | `uv sync` | `uv sync --extra ml` (torch CPU 2.15, MoGe 3.0.0 @74fbce0, opencv, pillow-heif) |
| Kết quả | số cố định của phòng thử phong2 | đo thật |
| Thời gian | tức thì | CPU: ~1 phút/ảnh lần đầu (gồm nạp model), cùng ảnh lần sau dùng cache |

`setup.ps1` / `setup.sh` tự cài `--extra ml` khi `.env` có `MEASURER=moge`. Model (`MOGE_MODEL`, mặc định
`Ruicheng/moge-2-vitl-normal`) lấy từ cache HuggingFace trên máy; nạp 1 lần, giữ trong process.
Trọng số **ghim phiên bản** `MOGE_REVISION` (mặc định `cb0e8bb`, bản đã đo phong2): nhánh `main` của repo HuggingFace
đã đổi và không còn `model.pt`, không ghim thì lần đầu có mạng `huggingface_hub` cập nhật `refs/main` và báo
"không tìm thấy model" dù file vẫn nằm trong cache (sự cố 12/12/2026: app hiện "Đo lỗi: /measure trả 500").
Kết quả MoGe được cache theo sha256 nội dung ảnh + model@revision ở `MOGE_CACHE_DIR` (mặc định `.cache/moge`, đã gitignore).

## Pipeline (port từ `D:\GraduationProject\DATN\room_measure`, bản 2026-12-07)
- `src/vision/pipeline/room_measure.py`: nguyên văn `measure.py` (bỏ CLI). Sàn = mặt phẳng ngang **thấp nhất**,
  `hist_peaks` tinh dưới 1 bin, hiệu chỉnh hướng thẳng đứng theo sàn + trần + tường, marker ArUco `DICT_4X4_50`.
  Không sửa theo lint (đã loại khỏi ruff); sửa thuật toán thì sửa cả bản gốc.
- `src/vision/pipeline/pairs.py`: nhánh `--vuong` của `eval_pairs.py`: `fuse_perpendicular` (ảnh A đo đủ 1 cạnh,
  ảnh B đo đủ cạnh kia, cạnh lớn = Dài), `pair_scales` (marker > cạnh đã biết, ảnh không có thông tin nối qua
  **trần**), vòng chỉnh tỉ lệ tới khi cạnh đã biết khớp < 0.5 cm. Bỏ phần vẽ ảnh.
- `src/vision/pipeline/moge_infer.py`: `load_image(1024)` + FOV từ EXIF + `run_moge`, khoá 1 luồng, cache `.npz`.
- `src/vision/measure.py`: `MoGeMeasurer` bọc lại theo interface `Measurer`; ảnh nhận đường dẫn file hoặc data URL.

## Giao thức chụp (đã chốt)
2 ảnh **vuông góc** (mỗi ảnh nhìn thẳng 1 bức tường khác hướng), thấy sàn + trần, 0.5x, cầm dọc.
Thang đo **bắt buộc**: marker ArUco A4 (`room_measure/marker_A4.pdf`, ô đen 150 mm) trong ít nhất 1 ảnh,
hoặc 1 cạnh đo thước (`known_side`: `dai` | `rong` | `cao`). Không có thang đo thì MoGe vitl lệch +5–7%.

## Kết quả thực nghiệm
| Phòng | Ảnh | Thang đo | Đo (D × R × C, m) | Thước | Sai số |
|---|---|---|---|---|---|
| phong2 | 5111 + 5114 | biết dài 2.73 | 2.73 × 2.436 × 2.296 | 2.73 × 2.42 × 2.27 | 0 / +0.66% / +1.15% |
| phong2 | 5111 + 5114 | không (ảnh không có marker) | 2.788 × 2.543 × 2.371 | | +2.1 / +5.1 / +4.5% |

Test `tests/test_moge_real.py` (đánh dấu `slow`, chỉ chạy khi `MEASURER=moge`) khoá dòng 1: sai số mọi cạnh < 2%.
`error_pct` trả về: 2% khi có thang đo, 10% khi không (giá trị tạm theo thực nghiệm trên, cập nhật khi đo thêm phòng).

## API
- `GET /health` → `{ status, service, measurer }`
- `POST /measure` (cần `X-Internal-Key` nếu đặt):
  `{ photos: [ảnh1, ảnh2], scale: { marker_mm?: 150, known_length_m?: 2.73, known_side?: "dai" } }`
  → `{ length_m, width_m, height_m, error_pct, mode, scale_how, notes[] }`.
  Ảnh = URL https ký (gateway lấy từ Cloudinary, vision tự tải, ≤ 50 MB), `data:image/...;base64,...` hoặc đường dẫn file.
  `422`: ảnh không đo được (không thấy sàn/tường/trần, file không tải được), `detail` là lý do tiếng Việt.
  `503`: chưa nạp được model (thiếu trọng số, mất mạng lần đầu). `500`: lỗi không lường trước, `detail` có tên lỗi,
  traceback ghi ở log vision. Gateway chuyển nguyên `detail` vào `measurement.error` để app hiện.
- `GET /textures` → `{ items: [{ id, name, surfaces[floor|wall|ceiling], category_id?, tile_cm?, cover_cm, image }] }`
  (thư viện mẫu bề mặt `data/textures/textures.json`, **không có giá**). `GET /textures/{id}/image` → ảnh PNG.
- `POST /retexture` (C3): `{ photo, surfaces: { floor?: "G03", wall?: "P02", ceiling?: "T01" } }`
  → `{ before_jpeg_b64, after_jpeg_b64, width, height, applied: [{ surface, texture_id, coverage_pct }], mode, notes[] }`.
  `before` = ảnh gốc đã xoay theo EXIF, thu về cạnh dài 1024 px, cùng khung với `after` (app so trước/sau khớp pixel).
  `422`: mẫu không có / sai bề mặt, ảnh hỏng, không thấy bề mặt đã chọn nào. Bề mặt chọn mà không thấy trong ảnh
  (phủ < 0,5%) thì bỏ qua và ghi `notes`.

Gateway gọi `/measure` trong **job nền** (số đo `processing` → `awaiting_confirmation` | `failed`), thợ xác nhận
hoặc sửa tay → `confirmed` (AGENTS.md luật 5). Xem `docs/03-services/gateway.md`.

## Retexture (C3)
Port từ `room_measure/retexture.py` (bản 2026-11-29) vào `src/vision/pipeline/retexture_core.py`, giữ nguyên thuật toán:
MoGe-2 → `measure_from_pointmap` tìm sàn/trần/tường (hệ Manhattan) → mỗi pixel có toạ độ thật (m) trên mặt phẳng →
UV texture theo `cover_cm` (vân gạch 60×60 hiện đúng 60×60 cm) → nhân độ sáng thấp tần của ảnh gốc (giữ bóng, đèn).
Đồ đạc không bị dán vì không nằm trên mặt phẳng. Bỏ khỏi bản port: `quote()` (tiền chỉ ở estimator, luật 1) và phần 3D.

- Interface `Retexturer` (`src/vision/retexture.py`): `MockRetexturer` (trả lại ảnh gốc, CI) và `MoGeRetexturer`
  (dùng chung `MoGeInfer` + cache `.npz` với `/measure`: ảnh đã đo thì xem trước chạy ngay, ~4 s CPU).
- Chọn bằng `RETEXTURER=mock|moge`; để trống = theo `MEASURER`.
- Thư viện mẫu: `TEXTURES_DIR` (mặc định `data/textures`). Thêm mẫu = thêm ảnh + 1 dòng `textures.json`
  (`cover_cm` = cm thật mà 1 ảnh phủ). Ảnh hiện tại là ảnh tổng hợp của room_measure, `category_id` nối sang nhóm C1.
- Vân vật liệu theo kích thước MoGe chưa chỉnh thang đo (lệch ~5%), đủ cho xem trước, không dùng để tính khối lượng.
- Test: `tests/test_retexture.py` (API + phòng hộp tổng hợp), `tests/test_retexture_real.py` (`slow`, ảnh phong2:
  tường phủ 44%, trần 19%).

## Tình trạng tường (B6, thử nghiệm)
Model ViT-B/16 phân 8 lớp (rêu, ẩm, nứt lớn, nứt nhỏ, bình thường, bong tróc sơn, bong vỡ vữa, ố bẩn) do hung train.
Cách train, số liệu, giới hạn: [wall-condition-model.md](wall-condition-model.md). Quyết định: ADR-0012.

- Interface `WallAssessor` (`src/vision/wall_condition.py`): `MockWallAssessor` (CI) và `VitWallAssessor`.
  Chọn bằng `WALL_ASSESSOR=mock|vit`; `vit` cần `uv sync --extra ml` và trọng số ở `WALL_MODEL_PATH`
  (mặc định `models/wall_quality/best_model.pth`, không có trong git), đúng `WALL_MODEL_SHA256`.
- `POST /wall-condition` (cần `X-Internal-Key` nếu đặt): `{ photo, grid?: 1..4 = 3 }`
  → `{ mode, model, width, height, grid, overall: [{ label, label_vi, p }] (top 3), overall_uncertain,
  tiles: [{ row, col, box: [x0, y0, x1, y1] (0..1), label, label_vi, confidence, uncertain }],
  findings: [{ label, label_vi, max_confidence, whole_image, tiles: [[hàng, cột]] }], notes[] }`.
  Ảnh như `/retexture` (URL ký, data URL, đường dẫn file), xoay theo EXIF, đọc được HEIC.
  `422`: ảnh hỏng / không tải được. `503`: thiếu torch, thiếu file trọng số hoặc sai sha256 (`detail` ghi lý do).
- Lỗi gợi ý = nhãn khác `Normal`, độ tin cậy ≥ 0,6 (`MIN_CONFIDENCE`, tạm). Ô dưới ngưỡng đánh dấu `uncertain`.
- Test: `tests/test_wall_condition.py` (gộp kết quả, API mock, thiếu model → 503; `slow`: nạp model thật).
