import '../../../core/network/api_client.dart';
import '../../../core/result/result.dart';

typedef Json = Map<String, dynamic>;

/// E1, E3, E5. Trạng thái chỉ đổi qua gateway; app gọi đúng hành động theo vai.
class QuotesRepository {
  QuotesRepository(this._api);
  final ApiClient _api;

  Future<Result<List<Json>>> list(String projectId) =>
      _api.get('/v1/projects/$projectId/quotes', (j) => [for (final q in j['items'] as List) q as Json]);

  /// Tab Báo giá: mọi báo giá của mọi dự án (kèm projectName, projectAddress, projectStatus), mới nhất trước.
  Future<Result<List<Json>>> listAll() => _api.get('/v1/quotes', (j) => [for (final q in j['items'] as List) q as Json]);

  Future<Result<Json>> get(String id) => _api.get('/v1/quotes/$id', (j) => j as Json);

  Future<Result<Json>> create(String projectId, String estimateId, {String priceTier = 'median'}) => _api.post(
      '/v1/projects/$projectId/quotes', {'estimateId': estimateId, 'priceTier': priceTier}, (j) => j as Json);

  Future<Result<Json>> update(String id, {String? priceTier, Json? terms}) =>
      _api.patch('/v1/quotes/$id', {'priceTier': ?priceTier, 'terms': ?terms}, (j) => j as Json);

  Future<Result<Json>> send(String id, {bool acknowledgeEstimated = false}) =>
      _api.post('/v1/quotes/$id/send', {if (acknowledgeEstimated) 'acknowledgeEstimated': true}, (j) => j as Json);

  Future<Result<Json>> revise(String id) => _api.post('/v1/quotes/$id/revise', {}, (j) => j as Json);

  /// Khách: approve | reject | request-revision
  Future<Result<Json>> respond(String id, String action, {String? note}) =>
      _api.post('/v1/quotes/$id/$action', {'note': ?note}, (j) => j as Json);
}
