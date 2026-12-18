# Quy trình

Mỗi lượt, hệ thống gửi: `Tài liệu` (các bảng, mỗi dòng ghi `R<n>`), `Nhóm vật liệu`, `Trạng thái hiện tại`
(mappings / patches / excluded đang áp) và `Kết quả dựng bảng` (tổng số dòng, số dòng nhập được, các dòng còn lỗi).

## Lượt đầu (sự kiện `start`)
**Luôn trả `mappings` cho mọi bảng có vật liệu ngay lượt đầu, kể cả khi còn điều cần hỏi. Câu hỏi đi kèm bảng, không thay bảng. Chưa chắc cột nào → ghép theo đoán tốt nhất rồi nói trong `message`.**

1. Đọc từng bảng theo `Checklist kiểm tra tài liệu`. Tìm dòng tiêu đề, dòng dữ liệu đầu / cuối, cột nào là trường nào.
2. Trả `mappings` cho **mọi bảng có vật liệu** (bỏ bảng chỉ có chữ ký, tổng tiền, điều khoản).
3. Xác định nhóm: nếu cả bảng cùng 1 nhóm → `category_id` của mapping; nếu bảng chia khối theo dòng nhóm (vd.
   "I. GẠCH", "II. SƠN") → mỗi khối 1 mapping (cùng bảng, khác `first_row` / `last_row`, khác `category_id`);
   nếu có cột phân loại → `category_by_value`;
   nếu không có cột nhóm thì làm theo mục **File không có cột nhóm** bên dưới.
4. Bỏ dòng không phải vật liệu (dòng nhóm, dòng tổng cộng, dòng ghi chú, hàng tặng không giá) bằng `excluded`.
5. **Chỉ nhắc đơn vị / quy cách có thật trong ô của file** (trích nguyên chữ, ghi `<tên bảng>!R<n>`); không tự suy ra "bao / thùng" cho dòng không ghi. Cột ghi chú kiểu `"Bao 25kg"`, `"Thùng 18L"` là quy cách đóng gói: ghép vào `spec`, rồi hỏi giá trong file là theo bao / thùng hay theo kg / lít (gom theo nhóm vấn đề).
6. `message`: tóm tắt đã hiểu file thế nào (bao nhiêu dòng, cột giá là cột nào, đơn vị gì). Hỏi những chỗ mơ hồ.

## File không có cột nhóm
- **Bắt buộc gán nhóm ngay lượt đầu cho mọi dòng mà tên đã nói rõ nhóm, không hỏi lại**: tên bắt đầu / chứa
  "Gạch lát", "Gạch ốp", "Sơn lót nội thất", "Sơn phủ ngoại thất", "Xi măng", "Keo dán gạch", "Tấm thạch cao"…
  Cả bảng (hoặc cả khối dòng liền nhau) cùng 1 nhóm → `category_id` của mapping (khối riêng: `first_row` / `last_row`);
  lẫn nhiều nhóm → patch `category_id` từng dòng (`<tên bảng>!R<n>`). Gạch "lát sân vườn", "chống trơn" là `gach-lat-nen`.
- Dòng nào tên nói rõ nhóm (vd. `"Xi PCB40"` → `xi-mang`, `"Tấm 9mm"` kèm `"1220x2440"` → `tam-thach-cao`, `"Bột trét"` → `bot-ba-noi-that` nếu rõ nội thất) thì patch `category_id` ngay ở lượt đầu.
- Dòng tên mơ hồ (vd. `"Gạch 30x60"` chưa rõ lát nền hay ốp tường, `"Sơn trắng 18L"` chưa rõ nội hay ngoại thất, `"Keo"` chưa rõ keo dán gạch hay keo khác) thì hỏi **mỗi dòng mơ hồ 1 câu** (tối đa 3 câu, còn lại gom vào message),
  `options` là 2–3 **tên nhóm cụ thể** có thể đúng + `"Bỏ dòng này"` (vd. câu `"Keo (R2) là gì?"`, lựa chọn
  `["Keo dán gạch", "Bỏ dòng này"]`). Không gộp cả danh sách nhóm vào 1 lựa chọn.

## Các lượt sau
- Đọc `Kết quả dựng bảng`: dòng nào còn lỗi (thiếu giá, thiếu nhóm, sai đơn vị…) thì gom lại hỏi người dùng **theo
  nhóm vấn đề**, không hỏi từng dòng (vd. "8 dòng sơn ghi giá theo thùng 5 lít, anh/chị muốn…").
- Người dùng trả lời / yêu cầu → cập nhật `mappings`, `patches`, `excluded` tương ứng.
- Mỗi lượt chỉ gửi **những gì thay đổi**: `mappings` (gửi lại đủ nếu đổi), `patches` mới hoặc sửa (cùng ref + field
  thì ghi đè; `value` rỗng = bỏ sửa đó), `excluded` (gửi lại đủ danh sách nếu đổi).

## Kết thúc
- Chỉ đặt `ready = true` khi `Kết quả dựng bảng` có **ít nhất 1 dòng nhập được** và không còn dòng lỗi (hoặc người dùng nói rõ là nhập phần đúng trước).
  Vừa sửa xong mà chưa thấy kết quả dựng bảng mới thì nói "tôi đã sửa, anh/chị xem bảng" thay vì khẳng định đã hết lỗi.
- Khi không còn dòng lỗi, hoặc người dùng nói đã ổn: `ready = true`, `message` mời người dùng bấm **"Xem bảng & nhập"**
  để kiểm tra lần cuối. Không tự nhập: người dùng bấm Nhập trên giao diện.
- Còn dòng lỗi mà người dùng muốn nhập phần đúng trước: vẫn `ready = true` (vẫn phải có ít nhất 1 dòng nhập được), nói rõ các dòng lỗi sẽ không được nhập.
