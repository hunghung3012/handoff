# ADR-0003: Thợ tạo dự án, khách chấp nhận lời mời

- Trạng thái: Đã chốt (2026-12-11, hung). Thay cho hướng "chủ nhà mời 1 thợ quen".

## Quyết định
- App là app của thợ: thợ tạo khách (SĐT + email) và tạo dự án.
- Tạo dự án sinh lời mời `pending`.
- Khách đăng nhập bằng đúng SĐT/email đó (đã xác thực) → thấy lời mời → **chấp nhận mới vào dự án**.
- 1 dự án = 1 thợ + 1 khách. Không có marketplace, không nhận nhiều báo giá.

## Hệ quả
Cần chuẩn hoá SĐT/email, index invite theo SĐT/email, Firestore rules theo `clientUid`.
