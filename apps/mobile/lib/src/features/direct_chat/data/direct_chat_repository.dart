import 'dart:typed_data';

import '../../../core/network/api_client.dart';
import '../../../core/result/result.dart';
import '../domain/direct_chat.dart';

/// E7 [6]: đọc và gửi tin qua các API chat của gateway.
class DirectChatRepository {
  DirectChatRepository(this._api);
  final ApiClient _api;
  Future<Result<List<DirectChatSummary>>> list() => _api.get(
    '/v1/chats',
    (j) => [
      for (final x in (j as ChatJson)['items'] as List)
        DirectChatSummary.fromJson(x as ChatJson),
    ],
  );
  Future<Result<DirectChatSummary>> byClient(String id) => _api.post(
    '/v1/chats/by-client/$id',
    <String, dynamic>{},
    (j) => DirectChatSummary.fromJson(j as ChatJson),
  );
  Future<Result<DirectChatSummary>> byProject(String id) => _api.post(
    '/v1/chats/by-project/$id',
    <String, dynamic>{},
    (j) => DirectChatSummary.fromJson(j as ChatJson),
  );
  Future<Result<DirectChatSummary>> get(String id) => _api.get(
    '/v1/chats/$id',
    (j) => DirectChatSummary.fromJson(j as ChatJson),
  );
  Future<Result<({List<DirectMessage> items, bool hasMore})>> messages(
    String id, {
    int? before,
    int? after,
  }) {
    final query = Uri(
      queryParameters: {
        'before': ?before?.toString(),
        'after': ?after?.toString(),
        'limit': '30',
      },
    ).query;
    return _api.get('/v1/chats/$id/messages?$query', (data) {
      final j = data as ChatJson;
      return (
        items: [
          for (final m in j['items'] as List)
            DirectMessage.fromJson(m as ChatJson),
        ],
        hasMore: j['hasMore'] as bool,
      );
    });
  }

  Future<Result<DirectMessage>> send(
    String id,
    String clientMsgId, {
    String? text,
    List<String> attachmentIds = const [],
  }) => _api.post('/v1/chats/$id/messages', {
    'clientMsgId': clientMsgId,
    'text': ?text,
    if (attachmentIds.isNotEmpty) 'attachmentIds': attachmentIds,
  }, (j) => DirectMessage.fromJson(j as ChatJson));
  Future<Result<int>> read(String id, int seq) => _api.post(
    '/v1/chats/$id/read',
    {'seq': seq},
    (j) => (j as ChatJson)['lastReadSeq'] as int,
  );
  Future<Result<List<DirectAttachment>>> upload(
    String id,
    List<(Uint8List, String)> files, {
    void Function(double)? onProgress,
  }) => _api.upload(
    '/v1/chats/$id/attachments',
    fields: const {},
    files: files,
    onProgress: onProgress,
    parse: (j) => [
      for (final a in (j as ChatJson)['items'] as List)
        DirectAttachment.fromJson(a as ChatJson),
    ],
  );
  Future<Result<String>> imageUrl(String id) => _api.get(
    '/v1/chat-attachments/$id/url',
    (j) => (j as ChatJson)['url'] as String,
  );
}
