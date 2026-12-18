// ApiClient giả: trả JSON mẫu theo đường dẫn, giữ nguyên repository thật (test màn đầy đủ + ảnh chụp màn hình).
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/core/di/injector.dart';
import 'package:handoff_mobile/src/core/network/api_client.dart';
import 'package:handoff_mobile/src/core/network/api_exception.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/core/session/session_cubit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_chat_realtime.dart';
import 'package:handoff_mobile/src/features/direct_chat/data/chat_socket.dart';

/// Khoá: 'GET /v1/...' hoặc chỉ đường dẫn (mọi method). Giá trị: hàm nhận body trả JSON.
typedef Routes = Map<String, Object? Function(Object? body)>;

class FakeApi extends ApiClient {
  FakeApi(super.session, this.routes);
  final Routes routes;

  /// Các lệnh ghi đã gọi: 'POST /v1/...'.
  final writes = <String>[];

  Result<T> _answer<T>(String method, String path, Object? body, T Function(dynamic) parse) {
    if (method != 'GET') writes.add('$method $path');
    final h = routes['$method $path'] ?? routes[path];
    if (h == null) return Err(ApiException('NOT_FOUND', 'Dữ liệu mẫu chưa có $method $path', status: 404));
    final r = Ok(parse(h(body)));
    if (method != 'GET') onWrite?.call();
    return r;
  }

  @override
  Future<Result<T>> get<T>(String path, T Function(dynamic json) parse) async => _answer('GET', path, null, parse);
  @override
  Future<Result<T>> post<T>(String path, Object? body, T Function(dynamic json) parse) async =>
      _answer('POST', path, body, parse);
  @override
  Future<Result<T>> put<T>(String path, Object? body, T Function(dynamic json) parse) async =>
      _answer('PUT', path, body, parse);
  @override
  Future<Result<void>> delete(String path) async => _answer('DELETE', path, null, (_) {});
  @override
  Future<Result<T>> patch<T>(String path, Object? body, T Function(dynamic json) parse) async =>
      _answer('PATCH', path, body, parse);
}

/// DI thật (đăng nhập ảo [role]) nhưng ApiClient là [FakeApi]. Nhớ `getIt<SessionCubit>().close()` cuối test.
/// [signIn] = false: không đăng nhập (không có hẹn giờ hết phiên), chỉ cần repository thật trên API giả.
Future<FakeApi> bootWithFakeApi(Routes routes, {UserRole role = UserRole.contractor, bool signIn = true}) async {
  await getIt.reset();
  SharedPreferences.setMockInitialValues({});
  await configureDependencies();
  final api = FakeApi(getIt(), routes)..onWrite = getIt<SwrCache>().clear;
  getIt
    ..unregister<ApiClient>()
    ..registerSingleton<ApiClient>(api)
    ..unregister<ChatRealtime>()
    ..registerSingleton<ChatRealtime>(FakeChatRealtime());
  if (signIn) {
    await getIt<SessionCubit>().signIn(
      SessionUser(uid: role == UserRole.contractor ? 'tho1' : 'kh1', role: role, dev: true),
    );
  }
  return api;
}
