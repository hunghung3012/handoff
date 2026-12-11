# apps/mobile (Flutter)

Chạy: `flutter run -d chrome` (test web) hoặc `flutter run` (máy thật).
URL gateway: `--dart-define=API_BASE_URL=http://localhost:8080` (mặc định như vậy). Android emulator dùng `http://10.0.2.2:8080`.

## Cấu trúc
```
lib/
  main.dart                 # khởi tạo DI rồi runApp
  src/
    app.dart                # MaterialApp.router
    core/
      config/               # AppConfig đọc --dart-define
      di/                   # GetIt: đăng ký service, repository
      network/              # Dio + interceptor auth + ApiException
      storage/              # KeyValueStore: web dùng SharedPreferences, mobile có thể thay Isar
      router/               # go_router
      result/               # Result<T> (thành công / lỗi), giống result_dart app cũ
    features/
      <feature>/
        domain/             # model thuần, interface repository
        data/               # repository gọi API
        presentation/       # Cubit + screen + widget
```

## Luật
- Không dùng `dart:io` trong code chung (web không có). Ảnh giữ dạng bytes.
- Không EventBus. Màn hình nghe Cubit; dữ liệu chung nghe stream repository.
- Không tính tiền ở app. Hiển thị số từ gateway, format bằng `intl`.
- Dev auth: màn hình đăng nhập dev chọn vai (thợ/khách), gửi `X-Dev-User`.

## Lấy lại từ app cũ (contruction-estimator)
Giữ: clean architecture theo module, Cubit, Dio, GetIt, Result, intl vi/en, Talker.
Bỏ: gọi Gemini từ client, tiền `double`, quantity `int`, EventBus, status tuỳ biến.
Có thể thêm sau: freezed + json_serializable, auto_route (cần build_runner).
