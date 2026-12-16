# Firebase Auth (A1, A4)

Firebase chỉ dùng để **đăng nhập** (và FCM sau này). Dữ liệu ở PostgreSQL (ADR-0006), ảnh ở Cloudinary (ADR-0007).
Vai trò thợ/khách do gateway giữ (bảng `users`), không dùng custom claim.

## Luồng (hung chốt 12/12/2026)
| Vai | Cách đăng nhập |
|---|---|
| Thợ | **Google** (popup trên web, `signInWithProvider` trên Android) hoặc **SĐT + OTP** |
| Chủ nhà (khách) | **Chỉ SĐT + OTP** (web dùng reCAPTCHA vô hình) |

1. Màn đăng nhập: chọn vai trước (Thợ / Chủ nhà) → hiện cách đăng nhập của vai đó.
2. App gửi `Authorization: Bearer <ID token>`; gateway kiểm bằng `firebase-admin` (service account), đọc
   `firebase.sign_in_provider` của token.
3. Lần đầu: app gọi `POST /v1/auth/register {role}`; gateway **chặn** sai cách: khách không phải `phone` → 403,
   thợ không phải `google.com` / `phone` → 403. Vai trò lưu ở bảng `users`, không đổi được từ app.
4. Khách thấy lời mời khớp **SĐT đã OTP** (ADR-0003). Email/mật khẩu: không dùng trong UI.

## Công tắc đăng nhập ảo
| | Gateway | App |
|---|---|---|
| Đăng nhập ảo (mặc định dev) | `AUTH_MODE=dev` | `--dart-define AUTH_MODE=dev` |
| Firebase | `AUTH_MODE=firebase` | `--dart-define AUTH_MODE=firebase` |
| Firebase + vẫn cho đăng nhập ảo để test | `ALLOW_DEV_LOGIN=true` | nút "Đăng nhập ảo (test)" |

`./scripts/dev.ps1` (mặc định `-Auth firebase` từ 16/12/2026; `-Auth dev` để chỉ đăng nhập ảo) đặt cả hai phía
(kèm `ALLOW_DEV_LOGIN=true`; thêm `-NoDevLogin` để tắt).
Phiên đăng nhập giữ **10 giờ** từ lúc đăng nhập (hung chốt 16/12/2026), rồi phải đăng nhập lại: app `SESSION_HOURS`,
gateway `SESSION_MAX_HOURS` (đổi cả hai: đặt `SESSION_HOURS=…` trong `.secrets/local.env`, dev.ps1 truyền cho cả hai).
**Production: `ALLOW_DEV_LOGIN=false`** (mặc định) — có test chặn `X-Dev-User` khi tắt.

## Tạo project trên Firebase Console (làm 1 lần, cần trình duyệt)
1. https://console.firebase.google.com → **Add project** → tên `handoff` (tắt Google Analytics cũng được).
2. Menu trái **Authentication** (Project shortcuts, hoặc Security → Authentication) → Get started → **Sign-in method**:
   - **Google**: Enable, chọn *Support email* → Save.
   - **Phone**: Enable. Mục *Phone numbers for testing* thêm số test (không gửi SMS thật, không tốn tiền):
     `+84 901 234 567` → mã `123456` (khách mẫu), `+84 912 345 678` → mã `654321` (thợ mẫu).
   - Email/Password: không cần.
   - Màn "Select a platform / Add app": bỏ qua, `flutterfire configure` tự đăng ký app web + Android.
3. **Authentication → Settings → Authorized domains**: có sẵn `localhost` (đủ cho `http://localhost:5173`).
4. **Project settings → Service accounts → Generate new private key** → lưu thành
   `D:\GraduationProject\DATN\handoff\.secrets\firebase-admin.json` (thư mục `.secrets/` không lên git).

## Nối code (đã làm 12/12/2026 cho `handoff-a0498`)
Firebase CLI dùng luôn service account (không cần `firebase login`):
```powershell
$env:GOOGLE_APPLICATION_CREDENTIALS = "$PWD\.secretsirebase-admin.json"
cd services/gateway; pnpm firebase:check     # in: Phone/Google đã bật, số test, domain, app đã đăng ký
pnpm firebase:sms-vn                         # chính sách vùng SMS: chỉ Việt Nam (thiếu → "SMS unable to be sent")
cd ../../apps/mobile
flutterfire configure --project handoff-a0498 --platforms web,android --yes --overwrite-firebase-options
```
Sinh/cập nhật: `apps/mobile/lib/firebase_options.dart`, `android/app/google-services.json`, `firebase.json`,
plugin google-services trong Gradle. App đã đăng ký: web `1:969571223482:web:6fa7…`, android `vn.handoff.handoff_mobile`.
Gateway `services/gateway/.env`: `FIREBASE_PROJECT_ID=<project-id>`,
`GOOGLE_APPLICATION_CREDENTIALS=` để trống (dev.ps1 tự trỏ tới `.secrets/firebase-admin.json`).

`lib/firebase_options.dart` chứa cấu hình **công khai** của app web/android (apiKey Firebase không phải bí mật;
bảo vệ bằng Authorized domains + App Check), được commit. Service account thì **không bao giờ** commit.

## Kiểm tra
Đã chạy thật (12/12/2026) với 2 số test, gateway `AUTH_MODE=firebase`, `ALLOW_DEV_LOGIN=false`: lấy ID token qua
Identity Toolkit → thợ chọn vai → tạo khách SĐT 0901234567 + dự án → khách chọn vai → thấy và chấp nhận lời mời →
xem được dự án; `X-Dev-User` bị 401, token giả 401.

```powershell
./scripts/dev.ps1 -Auth firebase
```
Mở http://localhost:5173 → chọn **Thợ** → Google (hoặc SĐT `+84912345678`, OTP `654321`) → tạo khách SĐT
`0901234567` + dự án → đăng xuất → chọn **Chủ nhà** → SĐT `+84901234567`, OTP `123456` → thấy lời mời.

Project hiện tại: `handoff-a0498` (gói Spark, miễn phí).
