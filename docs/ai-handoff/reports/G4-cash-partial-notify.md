# Báo cáo: G4-cash-partial-notify

Nhánh: `feature/G4-cash-partial-notify` (Claude merge sau khi kiểm) · Base: `6881a88`

[Kế hoạch G4](../plans/G4-cash-partial-notify.md) áp dụng cho phát sinh nhập số tiền đã xuất. Các đợt thường G1/G2 giữ nguyên.

## Commit theo bước

- [1] ca84a07 feat(G4): [1] store tiền mặt (provider cash, proof) + tin chat hệ thống (sender system, payload), migration 0028
- [2] a0c7b8b feat(G4): [2] ghi tiền mặt (toàn bộ / một phần, bắt buộc ghi chú hoặc ảnh), cộng chung đối soát, lịch sử có hình thức
- [3] de7d5ea feat(G4): [3] QR một phần: qr.svg?amount (1 … còn thiếu), cùng mã
- [4] 1f3a257 feat(G4): [4] tin hệ thống thanh toán trong chat thợ ↔ khách khi nhận tiền (không trùng khi webhook gửi lại, lỗi chat không chặn webhook)
- [5] caeaae8 test(G4): [5] tiền mặt toàn bộ lần đầu + tin hệ thống, webhook gửi lại giữ 1 tin
- [6] b9d44cb feat(G4): [6] biên nhận có cột Hình thức (Chuyển khoản / Tiền mặt)
- [7] 0a71584 feat(G4): [7] Flutter: ghi tiền mặt (toàn bộ / một phần, ghi chú hoặc ảnh), QR chọn số tiền, lịch sử chuyển khoản xanh lá / tiền mặt xanh dương
- [8] e761697 feat(G4): [8] Flutter: tin chat thanh toán khung xanh lá bấm xổ chi tiết, toast toàn app khi nhận tiền
- [9] c82f410 docs(G4): [9] Cập nhật máy trạng thái, bảng nghiệp vụ, ADR-0011, ADR-0015, OpenAPI và quy ước giao Codex ở hai README.

## Test

Worktree thiếu `.env` nên chạy từng phần theo mục 5 của kế hoạch. Kết quả tại [9] trừ khi ghi rõ bước khác.

| Phần | Lệnh hoặc cách kiểm tra | Kết quả |
|---|---|---|
| Gateway | `pnpm typecheck` và `pnpm test` | Typecheck sạch, 185 đạt, 1 bỏ qua |
| Gateway PostgreSQL | `pnpm test:pg` | hung xác nhận xanh sau [1] và [4]. Chưa chạy lại sau [5] trong worktree này vì thiếu `TEST_DATABASE_URL` hoặc `DATABASE_URL` |
| Estimator | `.venv\Scripts\python.exe -m pytest -q` | 104 đạt, 5 bỏ qua |
| Vision | `.venv\Scripts\python.exe -m pytest -q` | 31 đạt, 5 bỏ qua |
| Assistant | `.venv\Scripts\python.exe -m pytest -q` | 192 đạt, 1 không được chọn |
| Flutter [7] | `flutter analyze --no-pub` và `flutter test --no-pub test/change_orders_ui_test.dart` | Analyze sạch, 9/9 đạt |
| Flutter [8] | `flutter analyze --no-pub` và `flutter test --no-pub` trên 8 file bên dưới | Analyze sạch, 25/25 đạt, gồm cả 9 test phát sinh |
| OpenAPI | PyYAML kiểm tra khoá trùng và tham chiếu nội bộ, Ajv kiểm tra schema với dữ liệu hợp lệ và không hợp lệ | 126 đường dẫn, 11 tham chiếu hợp lệ, không trùng khoá. Các ca tiền mặt, QR và tin hệ thống đều đạt |

Ba bộ pytest đều có cảnh báo Starlette về việc dùng `httpx` với `TestClient`.

Lệnh Flutter tại [8] chạy từ `apps/mobile` với socket giả trong test chat.

```sh
flutter test --no-pub test/chat_payment_test.dart test/chat_socket_test.dart test/chat_widgets_test.dart test/direct_chat_test.dart test/direct_chats_screen_test.dart test/clients_ui_test.dart test/change_orders_ui_test.dart test/app_smoke_test.dart
```

Tại [9], Flutter không mở được `C:\flutter\bin\cache\lockfile` vì phiên này thiếu quyền ghi cache SDK.
Chưa chạy lại được analyze và toàn bộ test Flutter. Không có thay đổi mã ứng dụng sau [8].

## Tiêu chí xong (chép từ kế hoạch, đánh dấu)

- [x] Thợ ghi tiền mặt toàn bộ (mặc định) hoặc một phần, bắt buộc ghi chú hoặc ảnh; cộng chung, đủ → xanh + đợt "Đã nhận".
- [x] QR mặc định toàn bộ; bỏ tick nhập số → QR đúng số đó.
- [x] Lịch sử 2 màu (chuyển khoản xanh lá, tiền mặt xanh dương); biên nhận có cột Hình thức.
- [x] Mỗi lần nhận tiền có 1 tin hệ thống khung xanh lá trong chat thợ ↔ khách, bấm xổ chi tiết, ra vào lại thì đóng; không trùng khi webhook gửi lại.
- [x] Toast toàn app cho cả thợ và khách, bấm mở tab Phát sinh.
- [ ] README có quy ước báo "🤖 Giao Codex". Test cũ xanh.

Hai README đã có quy ước. Tiêu chí cuối chờ xác nhận toàn bộ test Flutter và PostgreSQL sau [5].

## Lệch kế hoạch

- [9] Tách `GET /v1/bank-transfers/unmatched` ra đúng đường dẫn đã có ở gateway. Bản OpenAPI cũ đặt nhầm thao tác này
  thành khoá `get` thứ hai của `/v1/bank-transfers/events`, khiến trình đọc YAML có thể bỏ mất mô tả SSE.

## Câu hỏi còn mở

Không có câu hỏi nghiệp vụ. Các giới hạn kiểm thử được ghi ở mục Test.


## Kiểm của Claude (22/12/2026)
Gateway typecheck sạch; vitest 185 (+1 skip) xanh; Postgres 186 xanh; estimator 104, assistant 192, vision 31 xanh; Flutter analyze sạch, 156 test xanh. Review từng bước: ổn, merge.
