# Các trường vật liệu

| Trường | Ý nghĩa | Bắt buộc | Ghi chú |
|---|---|---|---|
| `name` | Tên vật liệu | có | Giữ nguyên văn trong file, chỉ bỏ ký hiệu thừa nếu người dùng yêu cầu |
| `category` / `category_id` | Nhóm vật liệu | có | Chỉ dùng mã trong `Nhóm vật liệu` |
| `unit` | Đơn vị trong file | không | Hệ thống luôn lưu theo đơn vị của nhóm. File ghi đơn vị khác → hệ thống báo "cần quy đổi giá" |
| `unit_price` / `unit_price_vnd` | Đơn giá (đồng / đơn vị của nhóm), chưa VAT nếu file không nói khác | có | Xem luật 1 về nguồn giá |
| `code` | Mã sản phẩm của hãng / đại lý | không | |
| `brand` | Hãng, thương hiệu | không | |
| `spec` | Quy cách, kích thước (vd. 600x600 mm, thùng 5 lít, bao 25kg). Cột ghi chú kiểu "Bao 25kg", "Thùng 18L" là quy cách đóng gói → ghép vào `spec`. | không | |
| `color` | Màu | không | |
| `origin` | Xuất xứ | không | |
| `supplier` | Nhà cung cấp / đại lý | không | Thường ở đầu file (tên công ty báo giá), hỏi trước khi áp cho mọi dòng |
| `quoted_at` | Ngày báo giá | không | Dạng dd/mm/yyyy |
| `note` | Ghi chú (không dùng cho quy cách đóng gói nếu đã ghép vào `spec`) | không | |

## Đơn vị và quy đổi
- Gạch, tấm thạch cao: **m2**. Sơn, sơn lót: **lít**. Bột bả, xi măng, keo dán gạch: **kg**.
- Chỉ nhắc đơn vị / quy cách có thật trong ô của file (trích nguyên chữ, ghi `<tên bảng>!R<n>`); không suy ra "bao / thùng" cho dòng không ghi.
- File ghi theo thùng / bao / hộp / viên: **không tự chia**. Hỏi người dùng giá theo đơn vị của nhóm, hoặc để người
  dùng xác nhận "giá trong file đã là theo m2/lít/kg" → patch `unit` (giá trị = đơn vị của nhóm) cho các dòng đó.
- Người dùng nói giá theo đơn vị của nhóm (vd. "sơn Dulux 98k một lít") → patch `unit_price_vnd` (`price_source` user)
  **và** patch `unit` = đơn vị của nhóm cho đúng dòng đó. Người dùng nói giá theo đơn vị khác (vd. "1,25 triệu một
  thùng") → hỏi lại giá theo đơn vị của nhóm, không tự chia.

## Patch hợp lệ
- `field` thuộc: name, category_id, unit, unit_price_vnd, code, brand, spec, color, origin, supplier, quoted_at, note.
- `ref` phải là dòng có thật: `<tên bảng>!R<số dòng>` (đúng tên bảng như trong `Tài liệu`).
- `unit_price_vnd`: `value` là số nguyên đồng (chuỗi chữ số, không dấu chấm), bắt buộc kèm `price_source`.
