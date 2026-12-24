# services/estimator (Python)

Engine dự toán theo định mức. **Nơi duy nhất tính tiền.**

Chạy: `uv run uvicorn estimator.main:app --reload --port 8001`. Test: `uv run pytest`.

## Công thức

Mỗi hạng mục có mã định mức `N` và khối lượng `Q` tính theo đơn vị của việc (m², m, cái…).

- Hao phí tài nguyên `r`: `q_r = Q × coef_r(N)`
- Thành tiền tài nguyên: `cost_r = q_r × price_r(region)` với 3 mức giá min/median/max
- Trực tiếp phí = Σ cost_r (VL + NC + máy) + vật liệu khác (% VL chính) + máy khác (% máy chính)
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
uv run python -m estimator.catalog_import.run tt38
uv run python -m estimator.catalog_import.run prices      # đọc PDF trong data/raw/prices/... (gitignore)
uv run python -m estimator.catalog_import.run materials   # chỉ dựng lại danh mục vật liệu C1 (prices cũng chạy bước này)
```

### TT38 và bảng giá vùng (C2 [1.4])

Lệnh `tt38` đọc `data/catalog/tt38/works.json` sau khi lấy cấu hình và tài liệu Hà Nội từ
`data/catalog/catalog.json`. Migration 0003 thêm `work_items`, `work_groups` và thông tin nguồn giá.
Một lần nạp thay TT12 bằng 668 định mức đã đối chiếu văn bản gốc (`norms.verified=true`), 412 tài nguyên
TT38 và 1.236 bộ giá. Nếu đã nạp phiên bản trước [1.4], chạy lại `tt38` để cập nhật cờ xác minh.
Khởi động lại estimator sau khi nạp bằng CLI để đọc lại catalog.

Tám khóa và nhãn cũ nằm trong `works`. Lệnh `norms` chỉ dùng được trước khi chuyển sang TT38.
Sau khi chuyển, `prices` cập nhật dòng công bố Hà Nội và dựng lại danh mục C1, giữ nguyên bảng giá TT38.
Ba kỳ gốc là Đà Nẵng và TP.HCM tháng 11/2026, Hà Nội quý III/2026. J1 nạp kỳ khác, không thêm giá tạm TT12.
Từng tài nguyên lấy giá mới nhất có trong cùng thành phố. Nếu chỉ định kỳ, estimator chỉ tra đến kỳ đó.

Test `tests/test_tt38.py` đọc trực tiếp dữ liệu gốc, so 668 × 3 chi phí trực tiếp mức giữa với
`expected-totals.json`. Các mã trong `factor_100` dùng khối lượng 100 theo đơn vị gốc trong Excel.
Sai số tối đa 3 đồng do làm tròn từng dòng.

### Giá thị trường (C8)

`POST /market/analyze` nhận `items[{id, title, price_vnd, seller}]` (tối đa 100), trả từng món `sold_by`, `unit_clear`, `spec`, `price_per_m2`,
`unit_prices` và một `reference_range`. Hàm thuần trong `market.py`, không đọc DB, không nối với `/quote/calc`. Quy tắc: ADR-0022.

### Danh mục vật liệu (C1)

**3 khu vực (C2 [3.1–3.3]).** Lệnh `tt38` nạp luôn công bố giá Đà Nẵng và TP.HCM (tháng 11/2026) từ
`data/catalog/published/*.json.gz`, cùng công bố Hà Nội quý III/2026 nạp bằng `prices`. Danh mục dựng riêng từng khu vực
(`documents.region`); `/catalog/materials` và `/catalog/material-categories` nhận `region`, trả kèm văn bản nguồn.
10 nhóm quy đổi đơn vị dùng được cho dự toán. Các nhóm `keep_unit` (dây điện, ống nước, đèn, thép…) giữ đơn vị công bố, chỉ để
xem và thêm vào Của tôi; mỗi dòng vào nhóm đầu tiên khớp, còn lại vào "Khác". Dòng thiếu đơn vị hoặc giá ≤ 0 không hiện;
ô đơn vị bị lệch trong bảng Đà Nẵng được đọc lại và gắn cờ chưa kiểm chứng. Import hàng loạt chỉ nhận 10 nhóm quy đổi.
`catalog.material_categories` + `catalog.materials` (migration 0002), dựng bằng `estimator/materials.py` từ
`published_prices` theo quy tắc `material_categories` trong `catalog.json` (regex trên "nhóm + tên"; 1 dòng có thể
thuộc nhiều nhóm, vd. gạch ốp lát). TT38 kiểm nhóm theo `resources.category_id` và kiểm đơn vị của
từng tài nguyên. Nhiều cỡ gạch có thể chọn cùng nhóm sản phẩm. Dữ liệu mẫu và TT12 dùng
`material_categories.resource_id`.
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
- `surface_map` trong file định mức ánh xạ bề mặt và khóa cũ sang mã việc.
- Khi chưa có bảng Đà Nẵng, chế độ `files` dùng thêm một bản trong bộ nhớ của bảng mẫu Hà Nội chưa xác minh.
  Hai vùng có cùng số minh họa. Danh sách việc mẫu chỉ gồm các mã trong `data/norms`.

## Việc và nguồn giá (C2 [1.4], [1.5])

Các API nội bộ dùng `X-Internal-Key`. Vùng mặc định là `da-nang`.

### Tính dự toán

`POST /quote/calc` và các dòng thêm, bớt của `POST /quote/delta` nhận mã trong `work` trên mọi bề mặt.
`norm_code` tường minh được ưu tiên. Với TT38, `floor:tile` và `floor:AK.51280` cùng trả mã AK.51280
và nhãn cũ. Việc mới dùng nhãn `work_items.label`. Với việc nhập tay dùng `surface=other`, `work` bằng mã
và `quantity` dương. Thiếu mã hợp lệ hoặc thiếu giá trả 422.

Mỗi dòng tài nguyên trả `price_source` để hiển thị, `price_note` để tra chi tiết, `borrowed_from` là tên
thành phố cho mượn giá và `price_basis` theo bảng sau.

| Giá trị | Nguồn |
|---|---|
| `published` | Sở XD |
| `borrowed` | Mượn giá thành phố khác |
| `nearest` | Cỡ gần nhất |
| `computed` | Tính ra, gồm cả các dòng % khác |
| `reference` | Tham khảo tỉnh khác |
| `estimated` | Ước tính |
| `provisional` | Giá tạm cũ hoặc mẫu chưa xác minh |
| `contractor` | Vật liệu tự nhập hoặc giá thợ ghi đè có lý do cho vật liệu, công, máy |
| `catalog` | Sản phẩm chọn từ công bố Sở XD |

Gộp cảnh báo theo nguồn từ `borrowed` đến `provisional`, đếm từng mã tài nguyên một lần và hiện tối đa
5 tên. Các dòng % khác không phải tài nguyên riêng. Giá ước tính vẫn vào tổng.
`estimated_resources[]` gồm `id, name, lines, unit, unit_price`, với danh sách nhãn việc không trùng và
đơn giá giữa theo đồng. Chỉ những dòng thực sự còn dùng giá ước tính mới góp nhãn.

### Tra cứu việc

- `GET /catalog/work-items?region=&q=&group=&kind=&common=&offset=&limit=` trả
  `{region, total, offset, limit, groups, items}`. Mặc định lấy 30 dòng từ vị trí 0, tối đa 100.
  `kind` nhận `new` hoặc `repair`. Bỏ tham số khi muốn xem cả hai. `common=true` chỉ lấy 42 việc hay làm
  theo `common_rank`. Khi tìm, mọi từ phải có mặt trong mã, tên, từ khóa hoặc tên nhóm sau khi bỏ dấu.
  Ưu tiên khớp mã, nhãn chứa đủ từ, hạng hay làm rồi mã. `groups[]` trả `id, name, count` theo thứ tự nhóm,
  áp dụng bộ lọc hiện tại trừ `group` trước khi phân trang.
- Mỗi việc trả `code, label, group, kind, unit, surfaces, common_rank, note, unit_price, has_estimated`.
  `surfaces[]` chứa `{surface, work}` với khóa cũ nếu có. Mảng rỗng dành cho việc nhập tay.
  `unit_price` lấy từ `direct_cost.median` khi engine tính khối lượng 1, trước chi phí chung, lợi nhuận và VAT.
  Danh sách và chi tiết dùng chung kết quả tính theo vùng cho mỗi lần nạp catalog.
- `GET /catalog/work-items/{code}?region=` trả thêm `resources[]` với tên, nhóm vật liệu, hao phí, nguồn giá,
  đơn giá và thành tiền từng dòng. Mã không tồn tại trả 404. Vùng không có giá trả 422.

## Lịch thi công (F1 [5])

Hai API nội bộ dùng `X-Internal-Key`. Estimator chỉ tính ngày, không lưu lịch và không thay đổi
tiền, đợt thanh toán hay % tiến độ. Ngày theo dạng `YYYY-MM-DD`, tính cả ngày kết thúc.
Mỗi yêu cầu có từ 1 đến 200 việc. Mặc định làm thứ Hai đến thứ Bảy. Đặt `work_sunday: true`
để làm cả Chủ nhật. Dữ liệu sai, trùng mã việc hoặc kết quả vượt giới hạn ngày trả 422.

### Lập lịch nháp bằng `POST /schedule/plan`

```json
{
  "start_date": "2026-12-21",
  "workers": 2,
  "work_sunday": false,
  "lines": [
    {"index": 0, "norm_code": "AK.51240", "labor": [{"quantity": "6.8", "unit": "công"}]},
    {"index": 1, "norm_code": "AK.84112", "labor": [], "days": 1}
  ],
  "free_tasks": [{"id": "dry", "name": "Chờ khô", "days": 3, "kind": "wait"}],
  "order": ["line:0", "free:dry", "line:1"]
}
```

Trả `{tasks: [{ref, start, end, work_days, labor_cong, basis}], end_date}`. Ví dụ trên có
6,8 công chia 2 thợ, làm từ thứ Hai 21/12 tới thứ Năm 24/12. Chờ từ thứ Sáu đến hết Chủ nhật.
Dòng cuối bắt đầu và kết thúc thứ Hai 28/12, nên `end_date` là `2026-12-28`.

- `index` là chỉ số dòng dự toán từ 0. Gateway gửi `labor` đã lọc nhân công, có thể giữ nguyên
  dòng tài nguyên từ `/quote/calc` hoặc chỉ gửi `quantity` và `unit`. Nếu gửi cả `kind`
  thì chỉ `labor` được tính. Estimator cộng bằng `Decimal` đúng các lượng có đơn vị `công` hoặc
  `cong`, đã nhân khối lượng. `labor_cong` trả dạng chuỗi thập phân, việc tự thêm trả `null`.
- `workers` từ 1 đến 100. Dòng có thể ghi riêng `workers`. Các dòng tính theo công (`basis=norm`)
  liên tiếp cùng bước dùng tiếp phần ngày còn lại, kể cả khi số thợ thay đổi. Hai thanh có thể
  chung ngày. `work_days` đếm ngày làm mà thanh chiếm, tối thiểu 1. Bước mới bắt đầu vào
  ngày làm kế tiếp. Dòng thiếu công mặc định dành trọn 1 ngày (`basis=default`).
- Dòng có `days` và việc tự thêm dùng số ngày nguyên thợ nhập (`basis=manual`, 1–3650 ngày).
  `kind=work` bỏ ngày nghỉ. `kind=wait` đếm cả ngày nghỉ, có thể bắt đầu ngay Chủ nhật.
  Sau khi chờ xong, việc làm tiếp theo bắt đầu vào ngày làm kế tiếp.
- Nếu có `order`, mỗi `line:<index>` và `free:<id>` phải xuất hiện đúng một lần. Giữ nguyên
  thứ tự này. Nếu bỏ `order`, xếp các dòng theo [trade-order.json](../../data/schedule/trade-order.json)
  rồi theo `index`, cuối cùng nối `free_tasks` theo thứ tự gửi. Khớp tiền tố `norm_code` dài nhất
  trước, rồi tới nhóm trong catalog, cuối cùng là bước cuối phần thô. File có cả nhóm `sample`.
  Chỉ xếp việc có sẵn. Khởi động lại estimator sau khi sửa file thứ tự.

### Dời các việc sau bằng `POST /schedule/shift`

```json
{
  "work_sunday": false,
  "changed_ref": "line:0",
  "new_end": "2026-12-28",
  "tasks": [
    {"ref": "line:0", "start": "2026-12-21", "end": "2026-12-25"},
    {"ref": "free:dry", "start": "2026-12-26", "end": "2026-12-27", "kind": "wait"},
    {"ref": "line:1", "start": "2026-12-28", "end": "2026-12-29", "percent": "100"}
  ]
}
```

Gửi các thanh **trước khi đổi**, gồm cả `changed_ref`. Mỗi `ref` là chuỗi duy nhất.
Chỉ trả `{tasks: [{ref, start, end}]}` cho việc nối sau: bắt đầu **sau** ngày kết thúc cũ, hoặc bắt đầu đúng
ngày đó và còn kéo dài tiếp (việc cùng bước dùng nốt phần ngày). Việc đó phải chưa có `done: true` và chưa đạt `percent: 100`. Mặc định `kind=work`, `done=false`, `percent=0`.
Độ trễ là số ngày làm sau mốc cũ đến hết `new_end`. Không trễ thì trả `tasks: []`.
Việc làm dời hai mốc theo ngày làm. Việc Chờ dời ngày đầu theo cùng cách rồi giữ nguyên
độ dài theo ngày lịch. Ví dụ trên trễ 2 ngày làm, chỉ `free:dry` dời sang 29–30/12.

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
  F1 [3] in nhãn thợ xác nhận thay kèm ngày khách đồng ý khi có `quote.on_behalf.confirmed_on`,
  `change_orders[].on_behalf.confirmed_on`, `milestones[].on_behalf.confirmed_on` hoặc
  `handover_on_behalf.confirmed_on` trên biên bản bàn giao. Các trường này tùy chọn. Mốc hệ thống giữ nguyên.
- (sau) `POST /quote/check`: so báo giá thợ với định mức.
