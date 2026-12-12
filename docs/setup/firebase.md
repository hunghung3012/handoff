# Firebase Auth (A1, A4)

Firebase chỉ dùng để **đăng nhập** (và FCM sau này). Dữ liệu ở PostgreSQL (ADR-0006), ảnh ở Cloudinary (ADR-0007).
Vai trò thợ/khách do gateway giữ (bảng `users`), không dùng custom claim.

## Luồng
1. App đăng nhập Firebase: **SĐT + OTP** (web dùng reCAPTCHA vô hình) hoặc **email/mật khẩu** (tạo mới thì gửi thư xác thực).
2. App gửi `Authorization: Bearer <ID token>`; gateway kiểm bằng `firebase-admin` (service account).
3. Lần đầu: `GET /v1/me` trả `role: null` → app hỏi "Bạn là thợ hay chủ nhà" → `POST /v1/auth/register`.
4. Khách thấy lời mời khớp **SĐT đã OTP** hoặc **email đã xác thực** (ADR-0003).

## Công tắc đăng nhập ảo
| | Gateway | App |
|---|---|---|
| Đăng nhập ảo (mặc định dev) | `AUTH_MODE=dev` | `--dart-define AUTH_MODE=dev` |
| Firebase | `AUTH_MODE=firebase` | `--dart-define AUTH_MODE=firebase` |
| Firebase + vẫn cho đăng nhập ảo để test | `ALLOW_DEV_LOGIN=true` | nút "Đăng nhập ảo (test)" |

`./scripts/dev.ps1 -Auth firebase` đặt cả hai phía (kèm `ALLOW_DEV_LOGIN=true`; thêm `-NoDevLogin` để tắt).
**Production: `ALLOW_DEV_LOGIN=false`** (mặc định) — có test chặn `X-Dev-User` khi tắt.

## Tạo project trên Firebase Console (làm 1 lần, cần trình duyệt)
1. https://console.firebase.google.com → **Add project** → tên `handoff` (tắt Google Analytics cũng được).
2. **Build → Authentication → Get started → Sign-in method**:
   - **Email/Password**: Enable.
   - **Phone**: Enable. Mục *Phone numbers for testing* thêm số test (không gửi SMS thật, không tốn tiền):
     `+84 901 234 567` → mã `123456` (khách mẫu), `+84 912 345 678` → mã `654321` (thợ mẫu).
3. **Authentication → Settings → Authorized domains**: có sẵn `localhost` (đủ cho `http://localhost:5173`).
4. **Project settings → Service accounts → Generate new private key** → lưu thành
   `D:\GraduationProject\DATN\handoff\.secrets\firebase-admin.json` (thư mục `.secrets/` không lên git).

## Nối code (Claude/người dev chạy)
```powershell
firebase login                         # mở trình duyệt xác nhận (hoặc --no-localhost: dán mã)
cd apps/mobile
flutterfire configure --project <project-id> --platforms web,android   # sinh lib/firebase_options.dart
```
Gateway `services/gateway/.env`: `FIREBASE_PROJECT_ID=<project-id>`,
`GOOGLE_APPLICATION_CREDENTIALS=` để trống (dev.ps1 tự trỏ tới `.secrets/firebase-admin.json`).

`lib/firebase_options.dart` chứa cấu hình **công khai** của app web/android (apiKey Firebase không phải bí mật;
bảo vệ bằng Authorized domains + App Check), được commit. Service account thì **không bao giờ** commit.

## Kiểm tra
```powershell
./scripts/dev.ps1 -Auth firebase
```
Mở http://localhost:5173 → SĐT `+84912345678`, OTP `654321` → chọn "Thợ" → tạo khách SĐT `0901234567` + dự án →
đăng xuất → SĐT `+84901234567`, OTP `123456` → chọn "Chủ nhà" → thấy lời mời.
