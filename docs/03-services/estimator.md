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

## Dữ liệu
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
- (sau) `POST /quote/check`: so báo giá thợ với định mức.
