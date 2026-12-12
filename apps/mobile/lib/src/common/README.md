# lib/src/common — thành phần dùng chung

Theo cách tổ chức `lib/src/common/` của app cũ (contruction-estimator). `core/` là hạ tầng (DI, mạng, router,
phiên, bản đồ); `common/` là thứ màn hình dùng lại. Import gọn: `import '.../common/common.dart';`

| Thư mục | Thành phần | Dùng khi |
|---|---|---|
| `task/` | `BackgroundTasks` (GetIt) — `run(label, (onProgress) => …, success:, silent:, retryable:)` | mọi việc chạy lâu: tải ảnh, đo MoGe, tạo PDF. Tự hiện thanh trên cùng + báo xong / lỗi + Thử lại |
| `widgets/` | `AppShell` (đặt 1 lần ở `MaterialApp.builder`), `GlobalTopProgressBar`, `TaskFeedback` | đã gắn sẵn ở `app.dart`, màn hình không cần thêm gì |
| `extension/` | `context.toast('…')` | báo ngắn tại chỗ |
| `utils/` | `downloadPdf(context, path, filename)`, `vnd(số)` / tiền tệ, `download/save_file*` | tải file, định dạng tiền |

Ví dụ tải ảnh có thanh tiến trình theo %:
```dart
final r = await getIt<BackgroundTasks>().run(
  'Tải 2 ảnh',
  (onProgress) => repo.uploadPhotos(..., onProgress: onProgress),
  success: (v) => 'Đã tải lên ${v.length} ảnh',
);
```
Thêm thành phần mới: đặt đúng thư mục, export trong `common.dart`, thêm dòng vào bảng này, có test.
