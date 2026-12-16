# lib/src/common — thành phần dùng chung

Theo cách tổ chức `lib/src/common/` của app cũ (contruction-estimator). `core/` là hạ tầng (DI, mạng, router,
phiên, bản đồ); `common/` là thứ màn hình dùng lại. Import gọn: `import '.../common/common.dart';`

| Thư mục | Thành phần | Dùng khi |
|---|---|---|
| `state/` | `AsyncLoader<T>` (trạng thái tải: lần đầu / có dữ liệu / đang làm mới / lỗi; cache SWR qua `cacheKey`), `AsyncView<T>` (khung chờ sau 150 ms → dữ liệu / `EmptyState` chỉ khi đã tải xong / `ErrorState` + Thử lại / dải lỗi khi làm mới hỏng; kéo để làm mới), `SkeletonList.tiles/.cards`, `SwrCache` | MỌI màn tải dữ liệu. Không tự viết `CircularProgressIndicator` hay "Không có dữ liệu" nữa |
| `task/` | `BackgroundTasks` (GetIt) — `run(label, (onProgress) => …, success:, silent:, retryable:)` | mọi việc chạy lâu: tải ảnh, đo MoGe, tạo PDF. Tự hiện thanh trên cùng + báo xong / lỗi + Thử lại |
| `upload/` | `UploadController` (hàng đợi: từng file chờ / % / xong / lỗi / huỷ, thử lại từng file, song song 2), `UploadProgressTile` (ảnh nhỏ cục bộ + vòng % / ✓ / ⚠ Thử lại), `UploadProgressList`, `showUploadSheet` | mọi chỗ tải file lên: ảnh đo khu vực, logo, ảnh vật liệu. Cả lượt là 1 tác vụ nền → thanh trên cùng hiện % tổng |
| `upload/` | `PhotoAttachController` + `PhotoAttachField` (chọn ảnh → tải ngay, giữ `ids` để gửi kèm bản ghi; bỏ / thử lại từng ảnh), `PhotoThumbs` (dải ảnh đã lưu, bấm xem gốc), `TextPhotoDialog` (vài ô chữ + ảnh, trả (chữ, id ảnh)). Tải bằng `ProjectPhotosRepository` (`core/photos`) | ảnh tiến độ (F1), ảnh lỗi / ảnh đã sửa (H1) |
| `widgets/` | `AppShell` (đặt 1 lần ở `MaterialApp.builder`), `GlobalTopProgressBar`, `TaskFeedback` | đã gắn sẵn ở `app.dart`, màn hình không cần thêm gì |
| `widgets/` | `BeforeAfterSlider(before:, after:, aspectRatio:)` — 2 ảnh cùng khung chồng nhau, kéo vạch để so | xem trước vật liệu (C3), so ảnh tiến độ |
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
Ví dụ màn danh sách (khung chờ → dữ liệu / rỗng / lỗi, cache theo dự án):
```dart
late final _loader = AsyncLoader<List<Json>>(
  () => _repo.list(widget.projectId),            // nhiều request: chạy song song bằng (a, b).wait
  cacheKey: 'quotes:${widget.projectId}', cache: getIt<SwrCache>(), tasks: getIt<BackgroundTasks>(),
);
// initState: _loader.load();  dispose: _loader.dispose();  sau khi sửa: _loader.load()
AsyncView(
  loader: _loader,
  skeleton: const SkeletonList.cards(lines: 3),   // khớp bố cục thật
  isEmpty: (v) => v.isEmpty,
  empty: EmptyState(message: 'Chưa có báo giá.', actionLabel: 'Lập báo giá', onAction: …),
  builder: (_, items) => ListView(children: [...]),
)
```
Cache tự xoá sau mỗi lần ghi thành công (`ApiClient.onWrite`), nên không bao giờ hiện dữ liệu cũ sau khi sửa.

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
