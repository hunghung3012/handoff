import '../../../core/maps/geo_point.dart';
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

  Future<Result<Map<String,dynamic>>> priceRegion(String id, String? region) =>
      _api.patch('/v1/projects/$id', region == null ? {'regionSource':'address'} : {'region':region},
        (j)=>j as Map<String,dynamic>);

  /// B1: tạo dự án → gateway tự tạo lời mời cho khách.
  Future<Result<Project>> create({
    required String clientId,
    required String name,
    required String address,
    Place? location,
  }) =>
      _api.post(
        '/v1/projects',
        {'clientId': clientId, 'name': name, 'address': address, 'location': ?location?.toJson()},
        (j) => Project.fromJson((j as Map<String, dynamic>)['project'] as Map<String, dynamic>),
      );

  /// Thợ tự đổi trạng thái: `cancel` (khảo sát / đã báo giá → huỷ), `close` (bảo hành → đóng). Server kiểm bước hợp lệ.
  Future<Result<Map<String, dynamic>>> act(String id, String action) =>
      _api.post('/v1/projects/$id/$action', {}, (j) => j as Map<String, dynamic>);
}
