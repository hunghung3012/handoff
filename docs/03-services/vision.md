# services/vision (Python)

Đo phòng từ 2 ảnh bằng MoGe-2 (và sau này retexture).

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
- (sau) `POST /retexture`

Gateway gọi `/measure` trong **job nền** (số đo `processing` → `awaiting_confirmation` | `failed`), thợ xác nhận
hoặc sửa tay → `confirmed` (AGENTS.md luật 5). Xem `docs/03-services/gateway.md`.
