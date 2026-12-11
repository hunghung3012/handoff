import '../../../core/network/api_client.dart';
import '../../../core/result/result.dart';

typedef Json = Map<String, dynamic>;

/// Một hạng mục thợ chọn: phòng + bề mặt + công việc, có thể ghi đè giá vật liệu (kèm lý do).
class EstimateSelection {
  EstimateSelection({required this.roomId, required this.surface, required this.work, Map<String, Json>? overrides})
      : overrides = overrides ?? {};
  final String roomId;
  final String surface;
  final String work;

  /// resourceId → {min, median, max, reason}
  final Map<String, Json> overrides;

  Json toJson() => {'roomId': roomId, 'surface': surface, 'work': work, 'priceOverrides': overrides};
}

/// C2 + D2. Dự toán là nội bộ của thợ; tiền do estimator tính, app chỉ hiển thị.
class EstimatesRepository {
  EstimatesRepository(this._api);
  final ApiClient _api;

  Future<Result<Json>> catalog(String projectId) =>
      _api.get('/v1/projects/$projectId/catalog/works', (j) => j as Json);

  Future<Result<List<Json>>> list(String projectId) =>
      _api.get('/v1/projects/$projectId/estimates', (j) => [for (final e in j['items'] as List) e as Json]);

  Future<Result<Json>> create(
    String projectId,
    List<EstimateSelection> items, {
    num overheadPct = 10,
    num profitPct = 8,
    num vatPct = 10,
  }) =>
      _api.post(
        '/v1/projects/$projectId/estimates',
        {
          'items': [for (final i in items) i.toJson()],
          'markup': {'overheadPct': overheadPct, 'profitPct': profitPct, 'vatPct': vatPct},
        },
        (j) => j as Json,
      );
}
