import '../../../core/network/api_client.dart';
import '../../../core/result/result.dart';
import '../../catalog/domain/material.dart';
import '../domain/assistant.dart';

/// C5: gọi gateway (/v1/.../assistant). AI chạy ở services/assistant; app không giữ key.
class AssistantRepository {
  AssistantRepository(this._api);
  final ApiClient _api;

  Conversation _c(dynamic j) => Conversation.fromJson(j as Json);

  Future<Result<List<Conversation>>> list(String projectId) => _api.get(
      '/v1/projects/$projectId/assistant/conversations', (j) => [for (final c in (j as Json)['items'] as List) _c(c)]);

  Future<Result<Conversation>> create(String projectId, {String? title}) =>
      _api.post('/v1/projects/$projectId/assistant/conversations', {'title': ?title}, _c);

  Future<Result<Conversation>> get(String id) => _api.get('/v1/assistant/conversations/$id', _c);

  /// 1 lượt chat (AI có thể mất vài chục giây). [event]: proposal_confirmed | image_declined.
  Future<Result<Conversation>> send(String id, {String? text, String? photoId, String? event}) => _api.post(
      '/v1/assistant/conversations/$id/messages', {'text': ?text, 'photoId': ?photoId, 'event': ?event}, _c);

  Future<Result<Conversation>> setProposal(String id, List<ProposalLine> items) => _api.put(
      '/v1/assistant/conversations/$id/proposal', {'items': [for (final i in items) i.toJson()]}, _c);

  Future<Result<Conversation>> image(String id) => _api.post('/v1/assistant/conversations/$id/image', {}, _c);

  /// C5 [5]: chỉ gửi id ảnh phòng. Gateway đọc ảnh và kiểm quyền.
  Future<Result<Conversation>> inspect(String id, String photoId) =>
      _api.post('/v1/assistant/conversations/$id/retexture/inspect', {'photoId': photoId}, _c);

  /// C5 [5]: gateway trả 202 với tin đang tạo, kết quả đến qua socket.
  Future<Result<Conversation>> retexture(String id, RoomRenderOptions options) =>
      _api.post('/v1/assistant/conversations/$id/retexture', options.toJson(), _c);

  /// C5 [5]: chỉ gửi thay đổi có cấu trúc sau khi thợ bấm Chỉnh ảnh.
  Future<Result<Conversation>> editImage(String id, List<Json> changes) =>
      _api.post('/v1/assistant/conversations/$id/retexture/edit', {'changes': changes}, _c);

  Future<Result<Conversation>> finalize(String id) => _api.post('/v1/assistant/conversations/$id/finalize', {}, _c);
}
