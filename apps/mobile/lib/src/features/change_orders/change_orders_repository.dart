import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../core/auth/firebase_auth_service.dart';
import '../../core/config/app_config.dart';
import '../../core/di/injector.dart';
import '../../core/maps/maps.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../../core/result/result.dart';
import '../../core/session/session_cubit.dart';
import '../estimates/data/estimates_repository.dart';
import 'payment_event_adapter.dart' if (dart.library.js_interop) 'payment_event_adapter_web.dart';

class ChangeOrdersRepository {
  ChangeOrdersRepository(this._api);
  final ApiClient _api;

  Future<Result<List<Json>>> list(String projectId) =>
      _api.get('/v1/projects/$projectId/change-orders', (j) => [for (final c in j['items'] as List) c as Json]);

  /// [photoIds]: ảnh hiện trạng đã tải (kind survey).
  Future<Result<Json>> create(String projectId, String reason, List<Json> lines, {List<String> photoIds = const []}) =>
      _api.post('/v1/projects/$projectId/change-orders', {
        'reason': reason,
        'lines': lines,
        if (photoIds.isNotEmpty) 'photoIds': photoIds,
      }, (j) => j as Json);

  /// G4 [5]: gửi nguyên số đồng thợ nhập, không lập dòng dự toán.
  Json _manual(String? title, String reason, int amountVnd, List<String> photoIds) => {
    'kind': 'manual',
    if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
    'reason': reason.trim(),
    'amountVnd': amountVnd,
    'photoIds': photoIds,
  };

  /// G4 [5]: lưu nháp phát sinh nhập số tiền.
  Future<Result<Json>> createManual(
    String projectId, {
    String? title,
    required String reason,
    required int amountVnd,
    List<String> photoIds = const [],
  }) =>
      _api.post('/v1/projects/$projectId/change-orders', _manual(title, reason, amountVnd, photoIds), (j) => j as Json);

  /// G4 [5]: thay nội dung nháp, gồm cả danh sách ảnh còn giữ.
  Future<Result<Json>> updateManual(
    String id, {
    String? title,
    required String reason,
    required int amountVnd,
    List<String> photoIds = const [],
  }) => _api.put('/v1/change-orders/$id', _manual(title, reason, amountVnd, photoIds), (j) => j as Json);

  /// G4 [5]: xuất nháp và nhận transferRequestId để mở QR.
  Future<Result<Json>> export(String id) => _api.post('/v1/change-orders/$id/export', const {}, (j) => j as Json);

  /// G4 [7], [3]: gateway lấy số còn thiếu khi nhận toàn bộ, chỉ gửi địa điểm nếu thợ giữ lại.
  Future<Result<Json>> recordCash(
    String requestId, {
    required bool full,
    int? amountVnd,
    String? note,
    List<String> photoIds = const [],
    Place? location,
  }) => _api.post('/v1/bank-transfers/$requestId/cash', {
    'full': full,
    if (!full) 'amountVnd': amountVnd,
    if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
    'photoIds': photoIds,
    if (location != null)
      'location': {
        'lat': location.point.lat,
        'lng': location.point.lng,
        'addressText': location.addressText,
        'provider': ?location.provider,
      },
  }, (j) => j as Json);

  /// G4 [7]: mặc định dùng QR còn thiếu, chỉ truyền amount khi chuyển một phần.
  Future<Result<Uint8List>> qrSvg(String requestId, {int? amount}) =>
      _api.getBytes('/v1/bank-transfers/$requestId/qr.svg${amount == null ? '' : '?amount=$amount'}');

  /// G4 [5]: biên nhận khi đã nhận đủ tiền.
  Future<Result<Uint8List>> receipt(String requestId, {void Function(double)? onProgress}) =>
      _api.getBytes('/v1/bank-transfers/$requestId/receipt.pdf', onProgress: onProgress);

  /// G4 [5]: mỗi lượt nghe mở một kết nối SSE tới gateway, huỷ ngay cả khi còn chờ phản hồi.
  Stream<Json> paymentEvents(String projectId) => Stream.multi((out) async {
    final cancel = CancelToken();
    out.onCancel = cancel.cancel;
    final dio = Dio(BaseOptions(baseUrl: AppConfig.apiBaseUrl))..httpClientAdapter = paymentEventAdapter();
    try {
      final user = getIt<SessionCubit>().state.user;
      if (user == null) throw const ApiException('UNAUTHORIZED', 'Cần đăng nhập');
      final headers = {'Accept': 'text/event-stream'};
      if (user.dev) {
        headers['X-Dev-User'] = user.devHeader;
      } else {
        final token = await getIt<FirebaseAuthService>().idToken();
        if (token == null) throw const ApiException('UNAUTHORIZED', 'Phiên đăng nhập đã hết hạn');
        headers['Authorization'] = 'Bearer $token';
      }
      final response = await dio.get<ResponseBody>(
        '/v1/projects/$projectId/payment-events',
        options: Options(responseType: ResponseType.stream, headers: headers),
        cancelToken: cancel,
      );
      await for (final event in decodePaymentEvents(response.data!.stream)) {
        if (cancel.isCancelled) break;
        out.add(event);
      }
    } on DioException catch (error, stack) {
      if (!cancel.isCancelled) out.addError(ApiException.fromDio(error), stack);
    } catch (error, stack) {
      if (!cancel.isCancelled) out.addError(error, stack);
    } finally {
      dio.close(force: true);
      out.close();
    }
  });

  /// F1 [4]: thợ duyệt thay gửi onBehalf, các thao tác cũ giữ nguyên body.
  Future<Result<Json>> act(String id, String action, {String? note, Json? onBehalf}) =>
      _api.post('/v1/change-orders/$id/$action', {'note': ?note, 'onBehalf': ?onBehalf}, (j) => j as Json);
}

/// G4 [5]: dòng trống kết thúc một khối SSE. UTF-8 và cặp xuống dòng có thể bị chia giữa hai gói.
Stream<Json> decodePaymentEvents(Stream<List<int>> bytes) async* {
  var event = '';
  final data = <String>[];
  await for (final line in bytes.cast<List<int>>().transform(utf8.decoder).transform(const LineSplitter())) {
    if (line.isEmpty) {
      if (event == 'transfer' && data.isNotEmpty) yield jsonDecode(data.join('\n')) as Json;
      event = '';
      data.clear();
    } else if (line.startsWith('event:')) {
      event = line.substring(6).trim();
    } else if (line.startsWith('data:')) {
      data.add(line.substring(5).trimLeft());
    }
  }
}
