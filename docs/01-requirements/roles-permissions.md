# Phân quyền

| Tài nguyên | Thợ (chủ dự án) | Khách (đã chấp nhận lời mời) | Khách (chưa chấp nhận) |
|---|---|---|---|
| Khách hàng (danh bạ thợ) | CRUD của mình | – | – |
| Dự án | CRUD | Đọc | Chỉ thấy tên + tên thợ trong lời mời |
| Lời mời | Tạo, thu hồi, mời lại | Chấp nhận, từ chối | Chấp nhận, từ chối |
| Số đo, ảnh | CRUD, xác nhận | Đọc | – |
| Báo giá | Tạo, sửa draft, gửi | Đọc bản đã gửi, duyệt, yêu cầu sửa | – |
| Phát sinh | Tạo, gửi, huỷ | Duyệt, từ chối | – |
| Đợt thanh toán | Xác nhận đã nhận | Báo đã trả | – |
| Punch list | Báo đã sửa | Tạo, đóng, mở lại | – |

Kiểm tra quyền ở gateway (`src/shared/auth.ts`) và ở `infra/firebase/firestore.rules` (khách chỉ đọc trực tiếp khi `clientUid == request.auth.uid`).
