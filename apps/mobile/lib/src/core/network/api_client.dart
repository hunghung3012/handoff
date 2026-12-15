import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../config/app_config.dart';
import '../result/result.dart';
import '../session/session_cubit.dart';
import 'api_exception.dart';

/// Client duy nhất gọi gateway (AGENTS.md luật 3). Repository của feature dùng lớp này.
class ApiClient {
  ApiClient(this._session, [this._idToken]) : _dio = Dio(BaseOptions(baseUrl: AppConfig.apiBaseUrl)) {
    _dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) async {
      final user = _session.state.user;
      if (user != null && user.dev) {
        options.headers['X-Dev-User'] = user.devHeader;
      } else if (_idToken != null) {
        // Firebase: ID token tự làm mới trước khi hết hạn (getIdToken).
        final t = await _idToken();
        if (t != null) options.headers['Authorization'] = 'Bearer $t';
      }
      handler.next(options);
    }));
  }

  final SessionCubit _session;

  /// Lấy Firebase ID token (null ở AUTH_MODE=dev).
  final Future<String?> Function()? _idToken;
  final Dio _dio;

  Future<Result<T>> get<T>(String path, T Function(dynamic json) parse) =>
      _run(() => _dio.get(path), parse);

  Future<Result<T>> post<T>(String path, Object? body, T Function(dynamic json) parse) =>
      _write(() => _dio.post(path, data: body), parse);

  /// Tải nội dung nhị phân (PDF). [onProgress] 0–1 nếu server báo độ dài.
  Future<Result<Uint8List>> getBytes(String path, {void Function(double)? onProgress}) => _run(
        () => _dio.get<List<int>>(
              path,
              options: Options(responseType: ResponseType.bytes),
              onReceiveProgress: onProgress == null ? null : (got, total) => total > 0 ? onProgress(got / total) : null,
            ),
        (d) => Uint8List.fromList(d as List<int>),
      );

  Future<Result<T>> patch<T>(String path, Object? body, T Function(dynamic json) parse) =>
      _write(() => _dio.patch(path, data: body), parse);

  /// Xoá (204, không có body).
  Future<Result<void>> delete(String path) => _write(() => _dio.delete<void>(path), (_) {});

  Future<Result<T>> put<T>(String path, Object? body, T Function(dynamic json) parse) =>
      _write(() => _dio.put(path, data: body), parse);

  /// multipart/form-data (ảnh). Trường file tên `file`, lặp lại cho nhiều ảnh.
  Future<Result<T>> upload<T>(
    String path, {
    required Map<String, String> fields,
    required List<(List<int> bytes, String filename)> files,
    required T Function(dynamic json) parse,
    void Function(double fraction)? onProgress,
    CancelToken? cancelToken,
  }) =>
      _write(
        () => _dio.post(
          path,
          cancelToken: cancelToken,
          data: FormData.fromMap({
            ...fields,
            'file': [for (final (b, name) in files) MultipartFile.fromBytes(b, filename: name)],
          }),
          // % đã gửi; tới 100% thì server còn xử lý (Cloudinary) nên thanh dừng ở cuối tới khi xong.
          onSendProgress: onProgress == null ? null : (sent, total) => total > 0 ? onProgress(sent / total) : null,
        ),
        parse,
      );

  /// Gọi sau mỗi lần ghi thành công (POST/PATCH/PUT/DELETE, tải file): vd. xoá cache đọc (SwrCache).
  void Function()? onWrite;

  Future<Result<T>> _write<T>(Future<Response> Function() call, T Function(dynamic) parse) async {
    final r = await _run(call, parse);
    if (r is Ok) onWrite?.call();
    return r;
  }

  Future<Result<T>> _run<T>(Future<Response> Function() call, T Function(dynamic) parse) async {
    try {
      final res = await call();
      return Ok(parse(res.data));
    } on DioException catch (e) {
      return Err(ApiException.fromDio(e));
    }
  }
}
