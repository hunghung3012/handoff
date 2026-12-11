import '../../../core/network/api_client.dart';
import '../../../core/result/result.dart';
import '../domain/invite.dart';

/// A5–A6: lời mời của khách (khớp SĐT/email đã xác thực).
class InvitesRepository {
  InvitesRepository(this._api);
  final ApiClient _api;

  Future<Result<List<Invite>>> mine() => _api.get(
        '/v1/invites/mine',
        (j) => [for (final i in j['items'] as List) Invite.fromJson(i as Map<String, dynamic>)],
      );

  Future<Result<void>> accept(String id) => _api.post('/v1/invites/$id/accept', null, (_) {});
  Future<Result<void>> decline(String id) => _api.post('/v1/invites/$id/decline', null, (_) {});
}
