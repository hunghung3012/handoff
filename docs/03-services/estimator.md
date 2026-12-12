# services/estimator (Python)

Engine dự toán theo định mức. **Nơi duy nhất tính tiền.**

Chạy: `uv run uvicorn estimator.main:app --reload --port 8001`. Test: `uv run pytest`.

## Công thức (bản đầu)

Với mỗi hạng mục có khối lượng `Q` (m²) và mã định mức `N`:

- Hao phí tài nguyên `r`: `q_r = Q × coef_r(N)`
- Thành tiền tài nguyên: `cost_r = q_r × price_r(region)` với 3 mức giá min/median/max
- Trực tiếp phí = Σ cost_r (VL + NC + máy)
- Chi phí chung = trực tiếp × `overhead_pct` (mặc định 10%)
- Lợi nhuận = (trực tiếp + chung) × `profit_pct` (8%)
- Trước thuế = trực tiếp + chung + lợi nhuận; VAT = trước thuế × `vat_pct` (10%)
- Tổng = trước thuế + VAT, **làm tròn về đồng** (ROUND_HALF_UP) ở bước cuối của từng dòng tiền.

Tất cả là `Decimal`. Test vàng (golden) trong `tests/test_calc.py` khoá kết quả.

## Catalog (định mức + giá)

Hai nguồn, chọn bằng `CATALOG_SOURCE` trong `services/estimator/.env`:
- `files` (test/CI): `data/norms/*.json`, `data/prices/*.json`: **số mẫu**, khoá test vàng.
- `db` (máy dev, production): schema `catalog` trong Postgres (ADR-0006), nhập bằng script:

```powershell
cd services/estimator
uv sync --extra import
uv run python -m estimator.catalog_import.run migrate
uv run python -m estimator.catalog_import.run norms <VN_vi_workitems_costs_resources_DDC_CWICR.parquet>
uv run python -m estimator.catalog_import.run prices      # đọc PDF trong data/raw/prices/... (gitignore)
```

Cấu hình nhập: `data/catalog/catalog.json` (tài liệu nguồn, ánh xạ tên tài nguyên → id, công việc theo bề mặt,
quy tắc lấy giá, giá tạm). Bảng: `documents`, `resources`, `norms` (+ `issues`, `params`, `verified`),
`norm_resources`, `works`, `published_prices` (mọi dòng giá nguyên văn của công bố), `price_tables`, `prices`
(`basis` = `published` | `provisional`, `sources` = các sản phẩm đã dùng). Migration: `services/estimator/migrations/`.

Hiện có (2026-12-12):
- **Định mức** TT 12/2021/TT-BXD Phụ lục II (bản số hoá DDC CWICR): 58 mã nhóm AK.21 trát, AK.23 trát trần, AK.31 ốp,
  AK.51 lát, AK.66 trần thạch cao, AK.82 bả, AK.84 sơn. Tất cả `verified=false` (chưa đối chiếu văn bản gốc);
  36 mã có ghi chú (tên trộn chữ tiêu đề bảng, dòng số không tên = tham số phân loại, vd. AK.512x0 diện tích viên
  gạch 0,023…0,54 m²). Mã có tài nguyên chưa ánh xạ (vữa bê tông nhẹ, gạch chỉ) bị **chặn** khi tính (422).
- **Giá vật liệu** Sở XD Hà Nội quý III/2026, văn bản 03.02/2026/CBGVL-SXD (Phụ lục 1 + 2, 6.150 dòng): khoảng giá
  = P10 / trung vị / P90 các sản phẩm khớp quy tắc, bỏ giá lệch > 4 lần trung vị (thường ghi nhầm đơn vị thùng/lít).
  Có: xi măng PCB30, gạch lát, gạch ốp (1 mẫu), bột bả, sơn lót/phủ nội/ngoại thất, tấm thạch cao 9 mm.
- **Giá tạm** (`provisional`, báo giá hiện cảnh báo "Đơn giá tạm"): nhân công 3,5/7 và 4,0/7 (cần QĐ 2036/QĐ-SXD),
  ca máy cắt gạch, máy trộn (cần QĐ 2037/QĐ-SXD), vữa (cần cấp phối), xi măng trắng, giấy ráp, khung trần thạch cao.
- Phần máy khác (% máy chính) được tính như vật liệu khác.

## Dữ liệu mẫu (files)
- `data/norms/*.json`: mã định mức → danh sách tài nguyên + hệ số. Mẫu: AK.51240 (lát nền), AK.84xxx (sơn), AK.825xx (bả). Đối chiếu văn bản gốc trước khi dùng thật.
- `data/prices/*.json`: giá tài nguyên theo khu vực + quý, có `source` và `as_of`. Giá quá 180 ngày → cờ `stale`.
- `surface_map.json`: (bề mặt, loại công việc) → mã định mức.

## API
- `GET /health`
- `POST /quote/calc`: hạng mục + khu vực → BOQ chi tiết + tổng min/median/max.
- `GET /catalog/works?region=`: công việc chọn được theo bề mặt (`surface_map`) + vật liệu chính và giá hiện hành.
- `POST /geometry/areas`: số đo phòng (dài, rộng, cao, cửa) → diện tích sàn, trần, chu vi, tường thô, cửa, tường thực
  (chuỗi decimal 2 số lẻ). Cửa cao hơn trần hoặc tổng cửa ≥ tường → 422.
- `POST /quote/delta`: `{region, markup, add_items[], remove_items[]}` → tổng phần thêm − tổng phần bớt (cùng công thức `/quote/calc`, gồm chung + lãi + VAT).
- `POST /payments/schedule`: `{total_vnd, percents[]}` → `amounts_vnd[]`: làm tròn từng đợt, **đợt cuối nhận phần dư** để tổng đúng bằng giá trị hợp đồng. Tổng % ≠ 100 → 422.
- `POST /progress/overall`: `{lines: [{weight_vnd, percent}]}` → `overall_pct` (trung bình có trọng số giá trị, 2 số lẻ).
- `POST /contract/value`: `{base_vnd, change_orders_vnd[]}` → `{change_orders_vnd, total_vnd}`.
- `POST /documents/quote | contract | acceptance`: dữ liệu (đã kiểm quyền, đã có số tiền) → PDF A4 tiếng Việt
  (reportlab, font Be Vietnam Pro – OFL, `services/estimator/assets/fonts`). Chỉ trình bày, không tính tiền.
  Báo giá/hợp đồng in kèm mục "Lưu ý về nguồn giá và định mức" (giá tạm, định mức chưa đối chiếu).
- (sau) `POST /quote/check`: so báo giá thợ với định mức.
