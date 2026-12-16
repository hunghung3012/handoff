import '../../../core/network/api_client.dart';
import '../../../core/result/result.dart';
import '../domain/client.dart';

class ClientsRepository {
  ClientsRepository(this._api);
  final ApiClient _api;

  Future<Result<List<Client>>> list() => _api.get(
        '/v1/clients',
        (j) => [for (final c in j['items'] as List) Client.fromJson(c as Map<String, dynamic>)],
      );

  Future<Result<Client>> create({required String name, String? phone, String? email}) => _api.post(
        '/v1/clients',
        {'name': name, if (phone != null && phone.isNotEmpty) 'phone': phone, if (email != null && email.isNotEmpty) 'email': email},
        (j) => Client.fromJson(j as Map<String, dynamic>),
      );

  /// Thông tin 1 khách trong danh bạ của thợ (tab Tổng quan của dự án).
  Future<Result<Client>> get(String id) => _api.get('/v1/clients/$id', (j) => Client.fromJson(j as Map<String, dynamic>));
}
