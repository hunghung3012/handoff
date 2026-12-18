# Báo cáo: E7a-chat-core

Nhánh: `feature/E7a-chat-core` (Đợt 1 đã push, chưa merge) · Base: `0873187`

## Đợt 1

### Commit theo bước

- [1] `0f59176` feat(E7): [1] lưu cuộc chat và tin nhắn
- [2] `8af57ef` feat(E7): [2] lưu loại tài nguyên của tệp
- [5] `e0c1a27` refactor(E7): [5] tách giao diện chat dùng chung

### Đã làm

- Migration 0026, các bảng chat và hợp đồng Store cho memory/Postgres.
- FileStorage nhận và trả loại tài nguyên, mặc định là ảnh.
- Thành phần chat dùng chung, chuyển chat AI sang dùng thành phần chung, thêm test widget.
- Chưa làm [3], [4], [6], [7], [8] theo phân chia đợt.

### Test

- Gateway typecheck sạch. `pnpm test` đạt 148, bỏ qua 1 test chỉ dành cho Postgres.
- `pnpm test:pg` đạt 149.
- `flutter analyze` sạch. `flutter test` đạt 128, gồm test chat AI không sửa.
- `screenshots/chat_shot.dart` chạy trước và sau. Ảnh chat AI 786 × 1704 px không có pixel khác biệt.
- Lần chạy đầu `scripts/test-all.ps1` chưa xanh do lỗi kiểu dữ liệu, cảnh báo phân tích và thiếu lệnh `uv`. Đã sửa lỗi kiểu dữ liệu và cảnh báo. Chạy lại Gateway và Flutter thành công. Ba service Python chạy pytest bằng môi trường có sẵn, đạt lần lượt 109, 36, 20 test, có 1 test assistant được chọn bỏ qua. Chưa xác nhận lại chính script tổng với `uv`.

### Tiêu chí xong của kế hoạch

- [ ] Migration `0026_chats` chạy được trên DB trống và DB đang có dữ liệu (`pnpm db:migrate` 2 lần không lỗi). Đã chạy bộ test Postgres với schema tạm, chưa chạy riêng lệnh hai lần trên DB có dữ liệu.
- [ ] Thợ: chạm thẻ khách mở chat; ⋮ vẫn Sửa / Xoá; thẻ có xem trước + chấm chưa đọc; badge tab Khách hàng.
- [ ] Thợ / khách: icon chat ở thẻ "Thông tin khách" / "Thợ phụ trách" tab Tổng quan mở đúng cuộc.
- [ ] Khách: tab "Tin nhắn" thấy thợ + tên dự án chung; badge.
- [ ] Gửi chữ, gửi 1 / nhiều ảnh, xem ảnh to; mở 2 trình duyệt (thợ + khách, đăng nhập ảo) thấy tin tới ngay, "đang gõ…", "Đã xem".
- [ ] Tắt gateway rồi bật lại: app tự nối lại, tin gửi lúc rớt (lỗi) gửi lại được; không có tin hiện 2 lần.
- [x] Chat AI nhìn và chạy như cũ; `assistant_test.dart` không sửa mà xanh.
- [x] Không còn class chat private bị trùng (bong bóng / ô nhập / typing / avatar chỉ có 1 bản ở `common/widgets/chat/`).
- [ ] `scripts/test-all.ps1` xanh, `pnpm test:pg` xanh, `flutter analyze` sạch. Hai lệnh sau đạt, script tổng còn cần `uv`.
- [ ] Docs + openapi cập nhật ở [8].

### Lệch kế hoạch

Không.

### Câu hỏi còn mở

Không có câu hỏi cho Đợt 1. Các bước còn lại chờ đúng đợt được giao.