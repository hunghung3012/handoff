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
uv run python -m estimator.catalog_import.run materials   # chỉ dựng lại danh mục vật liệu C1 (prices cũng chạy bước này)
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

### Danh mục vật liệu (C1)
`catalog.material_categories` + `catalog.materials` (migration 0002), dựng bằng `estimator/materials.py` từ
`published_prices` theo quy tắc `material_categories` trong `catalog.json` (regex trên "nhóm + tên"; 1 dòng có thể
thuộc nhiều nhóm, vd. gạch ốp lát). Mỗi nhóm gắn 1 tài nguyên định mức (`resource_id`) và đơn vị của nó; nhóm không
gắn tài nguyên (keo dán gạch) chỉ để xem.
- **Quy đổi** về đơn vị tài nguyên, lưu câu giải thích `conversion`: đ/viên|tấm ÷ diện tích (kích thước đọc từ
  tên/quy cách: "60*60 cm", "1220x2440x9mm"; số ≤ 120 không ghi đơn vị coi là cm), đ/bao|lon|thùng ÷ quy cách
  ("Bao 40 Kg", "thùng 18L"), đ/tấn ÷ 1000. **Không** đổi kg ↔ lít (cần tỉ trọng) → `unit_price = NULL`: xem được,
  không chọn được.
- **Cờ** `verified=false` + `issues`: đơn vị ghi kích thước / trống (giả định đ/m²), giá lệch > 4× trung vị nhóm
  (thử "giá theo cả thùng" → chia quy cách), quy cách hộp mâu thuẫn kích thước.
- Giá công bố **chưa VAT** (`vat_included=false`). Id vật liệu = `<nhóm>:<sha1 dòng>` ổn định qua các lần nhập lại.
- Dữ liệu 2026-12-15: 271 sản phẩm / 10 nhóm, 196 chọn được (gạch lát 20, gạch ốp 22, sơn phủ nội thất 36/76,
  tấm thạch cao 10…). Khoảng giá thấp/giữa/cao của tài nguyên (`prices`) giữ nguyên làm mốc so sánh.

## Dữ liệu mẫu (files)
- `data/norms/*.json`: mã định mức → danh sách tài nguyên + hệ số. Mẫu: AK.51240 (lát nền), AK.84xxx (sơn), AK.825xx (bả). Đối chiếu văn bản gốc trước khi dùng thật.
- `data/materials/*.json`: nhóm + vật liệu mẫu (cùng tài nguyên `tile`, `paint` của định mức mẫu) cho test C1.
- `data/prices/*.json`: giá tài nguyên theo khu vực + quý, có `source` và `as_of`. Giá quá 180 ngày → cờ `stale`.
- `surface_map.json`: (bề mặt, loại công việc) → mã định mức.

## API
- `GET /health`
- `POST /quote/calc`: hạng mục + khu vực → BOQ chi tiết + tổng min/median/max.
- `GET /admin/price-tables`, `POST /admin/price-imports` (J1, cần `CATALOG_SOURCE=db` + `uv sync --extra import`):
  `{region, period (2026Q4), as_of, issuer, doc_no?, issued_on?, documents: [{title, pdf_b64, url?}], apply}` →
  `{table_id, applied, documents[{id, title, rows, priced}], prices[{resource_id, min, median, max, kept, dropped}],
  unmatched_rules[], provisional[], missing_resources[]}`. Cùng code với lệnh `catalog_import.run prices`
  (`catalog_import/prices.py`), quy tắc lấy giá ở `catalog.json` áp cho mọi PDF của lần nạp. `apply=false` chạy trong
  transaction rồi rollback (xem trước); `apply=true` ghi bảng giá `<region>-<period>`, dựng lại vật liệu C1, xoá cache
  catalog. Tài liệu mới id `<region>-<period>-<n>`.
- `GET /catalog/regions`: khu vực có bảng giá + kỳ giá mới nhất (`{items: [{id, name, period, as_of, verified}]}`), cho hồ sơ thợ.
- `GET /catalog/works?region=`: công việc chọn được theo bề mặt (`surface_map`) + vật liệu chính và giá hiện hành.
- `GET /catalog/material-categories?region=`: nhóm vật liệu + bộ lọc (hãng, kích thước, khoảng giá) + khoảng giá nhóm.
- `GET /catalog/materials?category&q&brand&size&min&max&resource_id&selectable&offset&limit`: tìm không dấu (mọi từ
  phải có), đã kiểm chứng trước rồi giá tăng dần.
- `GET /catalog/materials/{id}?region=`: chi tiết + văn bản nguồn + khoảng giá nhóm.
- `/quote/calc`, `/quote/delta`: mỗi hạng mục có thể kèm `materials: {resource_id: {material_id} | {custom: {...}}}`.
  Giá sản phẩm thay cả 3 mức; dòng tài nguyên có `material` (tên, hãng, quy cách, nguồn, cách quy đổi, cờ,
  `group_unit_price`, `diff_vs_median` = chênh chi phí so với giá trung vị nhóm). Sai nhóm / sai đơn vị / không quy đổi
  được / vật liệu không có / dùng cùng `price_overrides` cho 1 tài nguyên → 422 kèm thông điệp. Vật liệu chưa kiểm
  chứng hoặc thợ tự nhập → cảnh báo trong `warnings`.
- `POST /geometry/areas`: số đo phòng (dài, rộng, cao, cửa) → diện tích sàn, trần, chu vi, tường thô, cửa, tường thực
  (chuỗi decimal 2 số lẻ). Cửa cao hơn trần hoặc tổng cửa ≥ tường → 422.
- `POST /quote/delta`: `{region, markup, add_items[], remove_items[]}` → tổng phần thêm − tổng phần bớt (cùng công thức `/quote/calc`, gồm chung + lãi + VAT).
- `POST /payments/schedule`: `{total_vnd, percents[]}` → `amounts_vnd[]`: làm tròn từng đợt, **đợt cuối nhận phần dư** để tổng đúng bằng giá trị hợp đồng. Tổng % ≠ 100 → 422.
- `POST /progress/overall`: `{lines: [{weight_vnd, percent}]}` → `overall_pct` (trung bình có trọng số giá trị, 2 số lẻ).
- D3 (trong `/quote/calc`): hạng mục sàn có `room_dims {length_m, width_m}` và gạch đã chọn có kích thước viên
  (`size_label` / tên, vd. 600x600 mm) → khối lượng gạch = số viên theo sơ đồ cắt × diện tích viên (`tiling.py`:
  viên nguyên + dải cạnh, 1 viên cắt được floor(cạnh / phần dư) mảnh, thử 2 hướng đặt viên), thay hệ số định mức.
  Tài nguyên trả `cutting {tiles, full_tiles, cut_tiles, purchased_m2, waste_pct, norm_quantity, note}`.
  Chưa tính vỡ khi thi công, lát chéo, phòng không chữ nhật, gạch tường. Gateway gửi `room_dims` từ số đo đã xác nhận.
- `POST /estimates/compare` (C4): `{options: [{name, total_vnd, lines: [{key, label, amount_vnd, detail?}]}]}` (2–4,
  cùng mức giá, phương án đầu là gốc) → `{rows: [{key, label, amounts_vnd[], details[], diffs_vnd[]}], totals_vnd[],
  total_diffs_vnd[], total_diff_pcts[] (1 số lẻ), cheapest}`. Dòng thiếu ở 1 phương án → `null`.
- `POST /payments/deduct` (F3): `{amounts_vnd[] (đợt chưa trả, theo thứ tự trừ), deduct_vnd > 0}` →
  `{amounts_vnd[], deducted_vnd[], remaining_vnd}`: trừ lần lượt, mỗi đợt không âm; `remaining_vnd` = phần thợ hoàn.
- `POST /payments/reconcile` (G4): `{requested_vnd > 0, received_vnd[] (mỗi khoản > 0)}` →
  `{received_vnd, remaining_vnd, over_vnd, status: unpaid|partial|paid|overpaid}`: đối soát chuyển khoản.
- `POST /contract/value`: `{base_vnd, change_orders_vnd[]}` → `{change_orders_vnd, total_vnd}`.
- `GET /materials/import/template`, `POST /materials/import/parse | extract | apply` (C6): file mẫu Excel; đọc file theo mẫu
  → dòng chuẩn hoá hoặc lỗi dòng / cột. `extract` trả từng bảng với `rows` và `row_numbers` song song để xem vị trí
  trước khi lọc dòng trống (từ 1 trong từng sheet, bảng CSV hoặc bảng PDF). `apply` vẫn dùng vị trí trong `rows`
  để dựng bảng và kiểm nguồn giá (file / người dùng / Sở XD). [ADR-0013](../04-decisions/0013-ai-material-import-mapping.md).
- `POST /documents/receipt` (G4): biên nhận chuyển khoản (giao dịch ngân hàng đã khớp; cần chuyển, thực nhận, số tiền chênh lệch (VNĐ), chênh lệch Đủ/Dư/Thiếu; bằng chữ; mã SHA-256).
- `POST /documents/quote | contract | acceptance`: dữ liệu (đã kiểm quyền, đã có số tiền) → PDF A4 tiếng Việt
  (reportlab, font Be Vietnam Pro – OFL, `services/estimator/assets/fonts`). Chỉ trình bày, không tính tiền.
  Báo giá/hợp đồng in kèm mục "Lưu ý về nguồn giá và định mức" (giá tạm, định mức chưa đối chiếu).
- (sau) `POST /quote/check`: so báo giá thợ với định mức.
