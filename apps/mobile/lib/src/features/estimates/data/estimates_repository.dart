import '../../../core/network/api_client.dart';
import '../../../core/result/result.dart';
import '../../catalog/domain/material.dart';

export '../../catalog/domain/material.dart' show Json;

/// Một lựa chọn ứng với đúng bề mặt và khoá do catalog trả về.
class EstimateSelection {
  EstimateSelection({
    this.roomId,
    required this.surface,
    required this.work,
    required this.code,
    required this.label,
    required this.unit,
    this.quantity,
  });
  final String? roomId;
  final String surface, work, code, label, unit;
  String? quantity;
  String get key => '${roomId ?? "chung"}:$surface:$work';

  /// resourceId → {min, median, max, reason}
  final Map<String, Json> overrides = {};

  /// C1: resourceId → vật liệu đã chọn (gửi id, giá do server lấy).
  final Map<String, MaterialItem> materials = {};

  Json toJson() => {
    'roomId': ?roomId,
    'quantity': ?quantity,
    'surface': surface,
    'work': work,
    'priceOverrides': overrides,
    'materials': {for (final e in materials.entries) e.key: e.value.toRef()},
  };
}

/// C2 + D2. Dự toán là nội bộ của thợ; tiền do estimator tính, app chỉ hiển thị.
class EstimatesRepository {
  EstimatesRepository(this._api);
  final ApiClient _api;

  Future<Result<Json>> catalog(String projectId) => _api.get('/v1/projects/$projectId/catalog/works', (j) => j as Json);

  Future<Result<Json>> workItems(
    String projectId, {
    String q = '',
    String? group,
    String? kind,
    bool common = false,
    int offset = 0,
  }) {
    final query = Uri(
      queryParameters: {
        if (q.isNotEmpty) 'q': q,
        'group': ?group,
        'kind': ?kind,
        if (common) 'common': 'true',
        'offset': '$offset',
        'limit': '30',
      },
    ).query;
    return _api.get('/v1/projects/$projectId/catalog/work-items?$query', (j) => j as Json);
  }

  Future<Result<Json>> workDetail(String projectId, String code) =>
      _api.get('/v1/projects/$projectId/catalog/work-items/$code', (j) => j as Json);

  Future<Result<Json>> get(String id) => _api.get('/v1/estimates/$id', (j) => j as Json);

  Future<Result<List<Json>>> list(String projectId) =>
      _api.get('/v1/projects/$projectId/estimates', (j) => [for (final e in j['items'] as List) e as Json]);

  Json _body(List<EstimateSelection> items, num overheadPct, num profitPct, num vatPct) => {
    'items': [for (final i in items) i.toJson()],
    'markup': {'overheadPct': overheadPct, 'profitPct': profitPct, 'vatPct': vatPct},
  };

  /// Tính thử (không lưu): kết quả estimator (dòng, tài nguyên, vật liệu + chênh so với trung vị).
  Future<Result<Json>> preview(
    String projectId,
    List<EstimateSelection> items, {
    num overheadPct = 10,
    num profitPct = 8,
    num vatPct = 10,
  }) => _api.post(
    '/v1/projects/$projectId/estimates/preview',
    _body(items, overheadPct, profitPct, vatPct),
    (j) => j as Json,
  );

  /// [name]: tên phương án (C4), vd. Cơ bản / Cao cấp.
  Future<Result<Json>> create(
    String projectId,
    List<EstimateSelection> items, {
    num overheadPct = 10,
    num profitPct = 8,
    num vatPct = 10,
    String? name,
  }) => _api.post('/v1/projects/$projectId/estimates', {
    ..._body(items, overheadPct, profitPct, vatPct),
    'name': ?name,
  }, (j) => j as Json);

  /// C4: đổi tên phương án.
  Future<Result<Json>> rename(String id, String name) =>
      _api.patch('/v1/estimates/$id', {'name': name}, (j) => j as Json);

  /// C4: so 2–4 phương án ở mức giá [tier] (min | median | max). Chênh tiền do estimator tính.
  Future<Result<Json>> compare(String projectId, List<String> ids, {String tier = 'median'}) =>
      _api.post('/v1/projects/$projectId/estimates/compare', {'estimateIds': ids, 'tier': tier}, (j) => j as Json);
}
