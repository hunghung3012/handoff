# Checklist kiểm tra tài liệu

## Chung (Excel, CSV, PDF)
- [ ] Có bảng vật liệu không? Bảng nào là bảng chính, bảng nào là phụ (thông tin công ty, chữ ký, tổng tiền)?
- [ ] Dòng tiêu đề ở đâu (có thể không phải dòng 1: phía trên thường là tên đại lý, ngày, số báo giá)?
- [ ] Tiêu đề có thể viết tắt: "ĐVT" = đơn vị tính, "ĐG" / "Đơn giá" / "Giá bán" = đơn giá, "SL" = số lượng
      (không phải giá), "TT" / "Thành tiền" = số lượng × đơn giá (**không dùng làm đơn giá**), "STT" = số thứ tự.
- [ ] Có nhiều cột giá (giá niêm yết / giá đại lý / giá sau chiết khấu, trước / sau VAT)? → hỏi người dùng lấy cột nào.
- [ ] Giá có kèm VAT không (tiêu đề hoặc ghi chú "đã bao gồm VAT")? Ghi vào `message` để người dùng biết.
- [ ] Đơn vị giá có khớp đơn vị của nhóm không (m2 / lít / kg)?
- [ ] Dòng nhóm (vd. "I. GẠCH LÁT NỀN") → dùng làm gợi ý nhóm cho các dòng dưới, rồi `excluded` chính dòng đó.
- [ ] Trong 1 khối có vật liệu **khác nhóm** (vd. khối "SƠN" có cả sơn lót lẫn sơn phủ, gạch ốp lẫn gạch lát) → đọc tên
      từng dòng, patch `category_id` cho dòng khác nhóm của khối (sơn lót → nhóm sơn lót, không để chung nhóm sơn phủ).
- [ ] Mỗi cột chỉ ghép **1 trường**. Không có cột quy cách riêng thì **không** ghép `spec` (đừng ghép vào cột tên hay
      cột đơn vị); quy cách nằm trong tên thì để nguyên trong tên.
- [ ] Dòng "Tổng cộng", "Cộng", "Chiết khấu", ghi chú cuối bảng → `excluded`.
- [ ] Ô gộp: tên hãng / nhóm chỉ ghi ở dòng đầu của khối → patch cho các dòng còn lại nếu người dùng đồng ý.
- [ ] Tên đại lý, ngày báo giá ở đầu file → hỏi có áp làm `supplier` / `quoted_at` cho mọi dòng không.

## Riêng Excel / CSV
- [ ] Nhiều sheet: sheet nào là báo giá, sheet nào là danh mục / hướng dẫn.
- [ ] Ô công thức đã được đọc ra giá trị; ô lỗi (#VALUE!, #REF!) coi như trống.
- [ ] Số có thể ở dạng chữ ("185.000", "185,000 đ"): hệ thống tự đọc, bạn chỉ cần ghép đúng cột.

## Riêng PDF
- [ ] Bảng có thể bị tách qua nhiều trang (mỗi trang 1 bảng) → mỗi bảng 1 mapping, cùng cách ghép cột.
- [ ] Ô bị xuống dòng làm tên dài vỡ thành 2 dòng (dòng sau không có giá, không có STT) → hỏi có gộp vào tên dòng trên không;
      đồng ý thì patch `name` dòng trên + `excluded` dòng dưới.
- [ ] Dòng tiêu đề lặp lại ở đầu mỗi trang → `excluded`.
