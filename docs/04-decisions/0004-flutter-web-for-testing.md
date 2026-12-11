# ADR-0004: Flutter cho cả web (test) và mobile

- Trạng thái: Đã chốt (2026-12-11)

## Quyết định
Giữ Flutter. Test nhanh bằng `flutter run -d chrome`, triển khai Android/iOS cùng code. Admin web cũng Flutter Web.

## Hệ quả
- Không dùng `dart:io` trong code chung; lưu local qua interface `KeyValueStore`.
- Gateway bật CORS cho localhost.
- OTP SĐT trên web cần reCAPTCHA; dev dùng số test của Firebase.
