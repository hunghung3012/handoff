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
      _run(() => _dio.post(path, data: body), parse);

  /// Tải nội dung nhị phân (PDF).
  Future<Result<Uint8List>> getBytes(String path) => _run(
        () => _dio.get<List<int>>(path, options: Options(responseType: ResponseType.bytes)),
        (d) => Uint8List.fromList(d as List<int>),
      );

  Future<Result<T>> patch<T>(String path, Object? body, T Function(dynamic json) parse) =>
      _run(() => _dio.patch(path, data: body), parse);

  Future<Result<T>> put<T>(String path, Object? body, T Function(dynamic json) parse) =>
      _run(() => _dio.put(path, data: body), parse);

  /// multipart/form-data (ảnh). Trường file tên `file`, lặp lại cho nhiều ảnh.
  Future<Result<T>> upload<T>(
    String path, {
    required Map<String, String> fields,
    required List<(List<int> bytes, String filename)> files,
    required T Function(dynamic json) parse,
  }) =>
      _run(
        () => _dio.post(
          path,
          data: FormData.fromMap({
            ...fields,
            'file': [for (final (b, name) in files) MultipartFile.fromBytes(b, filename: name)],
          }),
        ),
        parse,
      );

  Future<Result<T>> _run<T>(Future<Response> Function() call, T Function(dynamic) parse) async {
    try {
      final res = await call();
      return Ok(parse(res.data));
    } on DioException catch (e) {
      return Err(ApiException.fromDio(e));
    }
  }
}
