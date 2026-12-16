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

Kiểm tra quyền chỉ ở gateway (`src/shared/auth.ts`, `src/shared/access.ts`): app không đọc DB trực tiếp (ADR-0006).
Quản trị (J1): `ADMIN_UIDS` / đăng nhập ảo vai admin ([ADR-0009](../04-decisions/0009-admin-by-uid-allowlist.md)).

## Cách đăng nhập theo vai (A1, A4)
| Vai | Cách đăng nhập hợp lệ | Kiểm ở đâu |
|---|---|---|
| Thợ | Google, SĐT + OTP | gateway `POST /v1/auth/register` (`firebase.sign_in_provider` ∈ `google.com`, `phone`) |
| Chủ nhà | SĐT + OTP | gateway (`phone`), để lời mời khớp đúng SĐT đã xác thực |
| (dev/test) | Đăng nhập ảo `X-Dev-User` | chỉ khi `AUTH_MODE=dev` hoặc `ALLOW_DEV_LOGIN=true` |
