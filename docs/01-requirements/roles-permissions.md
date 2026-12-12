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

## Cách đăng nhập theo vai (A1, A4)
| Vai | Cách đăng nhập hợp lệ | Kiểm ở đâu |
|---|---|---|
| Thợ | Google, SĐT + OTP | gateway `POST /v1/auth/register` (`firebase.sign_in_provider` ∈ `google.com`, `phone`) |
| Chủ nhà | SĐT + OTP | gateway (`phone`), để lời mời khớp đúng SĐT đã xác thực |
| (dev/test) | Đăng nhập ảo `X-Dev-User` | chỉ khi `AUTH_MODE=dev` hoặc `ALLOW_DEV_LOGIN=true` |
