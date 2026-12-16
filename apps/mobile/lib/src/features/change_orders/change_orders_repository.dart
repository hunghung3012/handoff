import '../../core/network/api_client.dart';
import '../../core/result/result.dart';
import '../estimates/data/estimates_repository.dart';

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

  /// send | cancel (thợ), approve | reject (khách)
  Future<Result<Json>> act(String id, String action, {String? note}) =>
      _api.post('/v1/change-orders/$id/$action', {'note': ?note}, (j) => j as Json);
}
