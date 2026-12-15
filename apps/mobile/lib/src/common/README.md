# lib/src/common — thành phần dùng chung

Theo cách tổ chức `lib/src/common/` của app cũ (contruction-estimator). `core/` là hạ tầng (DI, mạng, router,
phiên, bản đồ); `common/` là thứ màn hình dùng lại. Import gọn: `import '.../common/common.dart';`

| Thư mục | Thành phần | Dùng khi |
|---|---|---|
| `task/` | `BackgroundTasks` (GetIt) — `run(label, (onProgress) => …, success:, silent:, retryable:)` | mọi việc chạy lâu: tải ảnh, đo MoGe, tạo PDF. Tự hiện thanh trên cùng + báo xong / lỗi + Thử lại |
| `upload/` | `UploadController` (hàng đợi: từng file chờ / % / xong / lỗi / huỷ, thử lại từng file, song song 2), `UploadProgressTile` (ảnh nhỏ cục bộ + vòng % / ✓ / ⚠ Thử lại), `UploadProgressList`, `showUploadSheet` | mọi chỗ tải file lên: ảnh đo khu vực, logo, ảnh vật liệu. Cả lượt là 1 tác vụ nền → thanh trên cùng hiện % tổng |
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
Ví dụ tải ảnh có ô xem trước + % từng ảnh:
```dart
final up = UploadController<PhotoRef>(
  tasks: getIt<BackgroundTasks>(),
  upload: (f, onProgress, cancel) => repo.uploadOne(f.bytes, f.name, onProgress: onProgress, cancelToken: cancel),
);
unawaited(showUploadSheet(context, up, title: 'Ảnh đo', retryLabel: 'Tải lại ảnh'));
final r = await up.start([UploadFile(name, bytes)], label: 'Tải 2 ảnh', success: (v) => 'Đã tải lên ${v.length} ảnh');
```
Repository chỉ cần nhận `onProgress` + `cancelToken` và chuyển cho `ApiClient.upload`. Mỗi file 1 request để có % thật
từng file (server khử trùng theo sha256).

Thêm thành phần mới: đặt đúng thư mục, export trong `common.dart`, thêm dòng vào bảng này, có test.
