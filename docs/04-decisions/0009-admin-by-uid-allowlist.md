# ADR-0009: Quyền quản trị = danh sách uid trong cấu hình gateway

- Trạng thái: Đã chốt (2026-12-16).

## Bối cảnh
J1 (nạp công bố giá Sở XD) cần vai quản trị (AD). Bảng `users` chỉ có vai `contractor | client` (người dùng tự chọn
1 lần), không được cho người dùng tự xưng admin. Đồ án chỉ có 1–2 người quản trị.

## Quyết định
- Admin = uid nằm trong `ADMIN_UIDS` (biến môi trường gateway, cách nhau dấu phẩy) **hoặc** đăng nhập ảo vai `admin`
  (`X-Dev-User: uid:admin`, chỉ khi đăng nhập ảo được phép, xem AGENTS.md luật 11).
- Tài khoản admin vẫn có vai thợ / khách bình thường; quyền admin chỉ thêm các route `/v1/admin/*`
  (`shared/auth.ts`: `isAdmin`, `requireAdmin`). App hỏi `GET /v1/admin/me` để hiện nút quản trị.
- Thao tác admin làm thay đổi danh mục có bước xem trước (estimator chạy trong transaction rồi rollback) trước khi ghi.

## Hệ quả
- Đổi người quản trị = sửa `.env` gateway + khởi động lại, không cần migration.
- Khi cần nhiều admin / phân quyền chi tiết: ADR mới (bảng `admins` hoặc custom claim Firebase do server cấp).
