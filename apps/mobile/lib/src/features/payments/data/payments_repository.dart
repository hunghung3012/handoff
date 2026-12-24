import '../../../core/network/api_client.dart';
import '../../../core/result/result.dart';

typedef Json = Map<String, dynamic>;

/// G1–G3 (đợt thanh toán) + F1 (tiến độ). Số tiền do estimator chia, app chỉ hiển thị.
class PaymentsRepository {
  PaymentsRepository(this._api);
  final ApiClient _api;

  Future<Result<List<Json>>> milestones(String projectId) =>
      _api.get('/v1/projects/$projectId/milestones', (j) => [for (final m in j['items'] as List) m as Json]);

  /// F1 [4]: khách báo đã chuyển tiền hoặc thợ xác nhận thay bằng onBehalf.
  /// [proofPhotoIds]: ảnh chuyển khoản đã tải (kind payment).
  Future<Result<Json>> pay(String id, {String? note, List<String> proofPhotoIds = const [], Json? onBehalf}) =>
      _api.post('/v1/milestones/$id/pay', {
        'note': ?note,
        if (proofPhotoIds.isNotEmpty) 'proofPhotoIds': proofPhotoIds,
        'onBehalf': ?onBehalf,
      }, (j) => j as Json);

  /// Thợ: xác nhận đã nhận.
  Future<Result<Json>> confirm(String id) => _api.post('/v1/milestones/$id/confirm', {}, (j) => j as Json);

  Future<Result<Json>> progress(String projectId) => _api.get('/v1/projects/$projectId/progress', (j) => j as Json);

  /// F1 [2]: chỉ gửi các dòng thay đổi. Nhật ký độc lập có lines rỗng.
  Future<Result<Json>> updateProgress(
    String projectId,
    Map<int, double> percents, {
    String? note,
    String? workDate,
    int? workers,
    List<String> photoIds = const [],
    List<Json> photoTags = const [],
  }) =>
      _api.put(
        '/v1/projects/$projectId/progress',
        {
          'lines': [for (final e in percents.entries) {'index': e.key, 'percent': e.value}],
          'note': ?note,
          'workDate': ?workDate,
          'workers': ?workers,
          if (photoIds.isNotEmpty) 'photoIds': photoIds,
          if (photoTags.isNotEmpty) 'photoTags': photoTags,
        },
        (j) => j as Json,
      );
}
