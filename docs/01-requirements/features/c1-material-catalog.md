# Feature: Danh mục vật liệu & màn chọn vật liệu (C1)

- Trạng thái: xong (2026-12-15)
- Ưu tiên: P1
- Nguồn ý tưởng: OCE, CWICR; dữ liệu: công bố giá Sở XD Hà Nội 03.02/2026/CBGVL-SXD (quý III/2026)

## Vấn đề
Dự toán dùng khoảng giá thấp / trung vị / cao của cả nhóm (vd. "gạch lát nền"), nhưng khách hỏi "gạch nào, giá bao
nhiêu". Thợ cần chọn đúng sản phẩm, thấy giá có nguồn, và báo giá phải ghi sản phẩm đã chọn. Thợ cũng hay mua theo giá
đại lý riêng, không có trong công bố.

## Luồng
1. Thợ mở tab **Dự toán**, tick hạng mục (vd. Sàn: lát gạch). Dưới hạng mục hiện từng vật liệu chính
   (vd. "Gạch lát nền: chưa chọn (dùng khoảng giá nhóm)" + trung vị nhóm).
2. Bấm **Chọn vật liệu** → màn "Chọn vật liệu" chỉ hiện nhóm thay được tài nguyên đó: tìm (không dấu), lọc hãng /
   kích thước / khoảng giá, "Vật liệu của tôi" ở trên, sản phẩm công bố giá ở dưới (tải thêm theo trang).
3. Bấm 1 thẻ → chi tiết: giá/đơn vị (chưa VAT), nguồn (văn bản, trang), cách quy đổi đơn vị, cờ "chưa kiểm chứng",
   khoảng giá nhóm → **Chọn vật liệu này**.
4. App gọi **tính thử** (estimator) → dòng hiện "158.000 đ/m2 · Công bố giá …, tr. 66 · chênh −1.025.100 đ" và chi
   phí trực tiếp của hạng mục. Đổi / bỏ chọn bất kỳ lúc nào.
5. **Tính dự toán** → lưu; **Lập báo giá** → mỗi dòng báo giá ghi sản phẩm + nguồn giá; PDF báo giá / hợp đồng in
   "Vật liệu: … – nguồn giá: …". Khách xem được (không thấy đơn giá nhập của thợ).
6. Hồ sơ → **Vật liệu của tôi**: thêm sản phẩm tự nhập (nhóm, tên, hãng, quy cách, giá đ/đơn vị nhóm, nguồn giá, ảnh).

## Quy tắc nghiệp vụ
- Tiền chỉ estimator tính (ADR-0002). App gửi **id** vật liệu; giá vật liệu thợ nhập do gateway lấy từ DB.
- Vật liệu phải thuộc nhóm gắn đúng tài nguyên định mức của hạng mục (gạch lát → `tile_floor` của AK.512xx), đúng
  đơn vị, đã quy đổi được giá; sai → 422 kèm thông điệp ("… thuộc nhóm 'Sơn phủ nội thất', không dùng cho …").
- 1 tài nguyên: chọn sản phẩm **hoặc** ghi đè giá (có lý do), không cả hai.
- Giá sản phẩm thay cả 3 mức (thấp = giữa = cao); khoảng giá nhóm vẫn trả về để so sánh, kèm chênh chi phí so với
  trung vị (`diff_vs_median`).
- Sản phẩm chưa kiểm chứng (đơn vị mơ hồ, giá lệch, quy cách mâu thuẫn) hoặc giá thợ nhập → cảnh báo trong dự toán.
- Giá công bố là **chưa VAT**; VAT cộng ở tổng báo giá như cũ.
- Báo giá đã duyệt bất biến: sản phẩm được snapshot vào dòng báo giá.

## Trạng thái liên quan
Không thêm trạng thái. Chọn vật liệu chỉ khi dự án `surveying` / `quoted` (như lập dự toán). Sau ký: phát sinh (F3)
chưa nhận vật liệu (ngoài phạm vi).

## API
| Method | Path | Ai gọi | Body | Trả về |
|---|---|---|---|---|
| GET | /v1/catalog/categories | thợ | – | nhóm + hãng, kích thước, khoảng giá, khoảng giá nhóm |
| GET | /v1/catalog/materials?category&q&brand&size&min&max&resourceId&selectable&page&pageSize | thợ | – | `{total, page, items[], mine[]}` |
| GET | /v1/catalog/materials/:id | thợ | – | chi tiết + văn bản nguồn + khoảng giá nhóm |
| GET/POST | /v1/me/materials | thợ | `{categoryId, name, brand?, spec?, unitPriceVnd, note?}` | vật liệu thợ nhập (đơn vị theo nhóm) |
| PATCH/DELETE | /v1/me/materials/:id | thợ (chủ) | như trên (một phần) | vật liệu / 204 |
| POST | /v1/me/materials/:id/photo | thợ (chủ) | multipart `file` | vật liệu + `photoUrl` |
| POST | /v1/projects/:id/estimates/preview | thợ | như tạo dự toán | kết quả estimator (không lưu) |
| POST | /v1/projects/:id/estimates | thợ | `items[].materials: {resourceId: {materialId} \| {contractorMaterialId}}` | dự toán |

Estimator: `GET /catalog/material-categories`, `GET /catalog/materials`, `GET /catalog/materials/{id}`,
`/quote/calc` nhận `materials` (docs/03-services/estimator.md).

## Dữ liệu
- Postgres `catalog.material_categories`, `catalog.materials` (estimator migration 0002), dựng từ `published_prices`
  theo `material_categories` trong `data/catalog/catalog.json` (lệnh `catalog_import.run materials`).
- `app.contractor_materials` (gateway migration 0008).
- `estimates.items[].materials`, `quotes.lines[].materials` (snapshot: tên, hãng, quy cách, nhóm, nguồn, cờ).

## Màn hình
- Dự toán: dòng vật liệu dưới mỗi hạng mục đã tick + chi phí tính thử.
- "Chọn vật liệu" (`features/catalog/presentation/material_picker_screen.dart`), chi tiết vật liệu (bottom sheet).
- "Vật liệu của tôi" (Hồ sơ → nút) + xem công bố giá (chế độ chỉ xem).
- Báo giá (thợ + khách): "↳ Vật liệu: … (nguồn giá: …)". PDF báo giá / hợp đồng.
- Tải dữ liệu chạy qua `BackgroundTasks` (thanh tiến trình trên cùng).

## Test cần có
- [x] Quy đổi: viên/tấm ÷ diện tích, bao/thùng ÷ quy cách, tấn ÷ 1000, kg ≠ lít; cờ đơn vị mơ hồ / lệch / hộp
  (`services/estimator/tests/test_materials.py`); dữ liệu thật (`test_catalog_db.py`).
- [x] API tìm / lọc / chi tiết, tính với vật liệu, chặn sai nhóm / đơn vị / không quy đổi / trùng ghi đè
  (`test_materials_api.py`), PDF in vật liệu (`test_documents.py`).
- [x] Gateway: proxy, vật liệu thợ nhập (quyền chủ, đơn vị theo nhóm, ảnh), dự toán + tính thử + báo giá snapshot,
  khách xem, PDF (`services/gateway/test/catalog.test.ts`, chạy cả Postgres).
- [x] Widget: màn chọn (danh sách, nhãn nguồn, cờ, giá nhóm, tải thêm, tìm, lọc, chi tiết, chọn / không chọn được)
  (`apps/mobile/test/material_picker_test.dart`).

## Thử nhanh
`cd services/gateway; pnpm seed:materials` (stack đang chạy, đăng nhập ảo bật): dự án "Nhà anh An – phòng khách
(mẫu chọn vật liệu)", 4 hạng mục đã chọn sản phẩm (gạch, bột bả, sơn lót, sơn phủ) + 1 vật liệu thợ tự nhập (sơn trần),
báo giá đã gửi (chưa duyệt).

## Ngoài phạm vi
- Phát sinh (F3) chọn vật liệu; ảnh sản phẩm của công bố giá; quy đổi kg ↔ lít cho sơn (cần tỉ trọng từng sản phẩm);
  vữa / keo dán gạch thay vữa lót (định mức khác); so sánh phương án (C4); AI gợi ý (C5).
