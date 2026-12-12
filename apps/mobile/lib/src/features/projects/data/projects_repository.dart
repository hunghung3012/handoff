import '../../../core/network/api_client.dart';
import '../../../core/result/result.dart';
import '../domain/project.dart';

class ProjectsRepository {
  ProjectsRepository(this._api);
  final ApiClient _api;

  /// Thợ: dự án mình tạo. Khách: dự án đã chấp nhận lời mời.
  Future<Result<List<Project>>> list() => _api.get(
        '/v1/projects',
        (j) => [for (final p in j['items'] as List) Project.fromJson(p as Map<String, dynamic>)],
      );

  /// Chi tiết (trạng thái, hợp đồng). Thợ chủ hoặc khách đã chấp nhận.
  Future<Result<Map<String, dynamic>>> get(String id) =>
      _api.get('/v1/projects/$id', (j) => j as Map<String, dynamic>);

  /// B1: tạo dự án → gateway tự tạo lời mời cho khách.
  Future<Result<Project>> create({
    required String clientId,
    required String name,
    required String address,
    double? lat,
    double? lng,
    String? placeSource,
  }) =>
      _api.post(
        '/v1/projects',
        {'clientId': clientId, 'name': name, 'address': address, 'lat': ?lat, 'lng': ?lng, 'placeSource': ?placeSource},
        (j) => Project.fromJson((j as Map<String, dynamic>)['project'] as Map<String, dynamic>),
      );
}
