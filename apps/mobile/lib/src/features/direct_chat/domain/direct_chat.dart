import 'dart:typed_data';

typedef ChatJson = Map<String, dynamic>;

enum DirectSendState { sending, sent, failed }

/// E7 [6]: thông tin cuộc chat trong danh sách và trên đầu màn hình.
class DirectChatSummary {
  const DirectChatSummary({
    required this.id,
    required this.clientId,
    required this.contractorId,
    required this.name,
    required this.hasAccount,
    required this.projects,
    required this.unread,
    required this.myLastReadSeq,
    required this.peerLastReadSeq,
    this.phone,
    this.preview,
    this.lastAt,
    this.lastSeq,
  });
  final String id, clientId, contractorId, name;
  final String? phone, preview;
  final DateTime? lastAt;
  final int? lastSeq;
  final bool hasAccount;
  final List<(String, String)> projects;
  final int unread, myLastReadSeq, peerLastReadSeq;

  factory DirectChatSummary.fromJson(ChatJson j) {
    final peer = j['peer'] as ChatJson;
    final last = j['lastMessage'] as ChatJson?;
    return DirectChatSummary(
      id: j['id'] as String,
      clientId: j['clientId'] as String,
      contractorId: j['contractorId'] as String,
      name: peer['name'] as String,
      phone: peer['phone'] as String?,
      hasAccount: peer['hasAccount'] as bool,
      projects: [
        for (final p in (j['projects'] as List? ?? const []))
          ((p as ChatJson)['id'] as String, p['name'] as String),
      ],
      unread: j['unread'] as int,
      myLastReadSeq: j['myLastReadSeq'] as int,
      peerLastReadSeq: j['peerLastReadSeq'] as int,
      preview: last?['preview'] as String?,
      lastAt: DateTime.tryParse(last?['createdAt'] as String? ?? ''),
      lastSeq: last?['seq'] as int?,
    );
  }

  DirectChatSummary withRead({
    int? mine,
    int? peer,
    int? unread,
    String? preview,
    DateTime? lastAt,
    int? lastSeq,
  }) => DirectChatSummary(
    id: id,
    clientId: clientId,
    contractorId: contractorId,
    name: name,
    phone: phone,
    hasAccount: hasAccount,
    projects: projects,
    unread: unread ?? this.unread,
    myLastReadSeq: mine ?? myLastReadSeq,
    peerLastReadSeq: peer ?? peerLastReadSeq,
    preview: preview ?? this.preview,
    lastAt: lastAt ?? this.lastAt,
    lastSeq: lastSeq ?? this.lastSeq,
  );
}

/// E7 [6]: ảnh đính kèm và dữ liệu ảnh cục bộ khi đang gửi.
class DirectAttachment {
  const DirectAttachment({
    required this.id,
    this.thumbUrl,
    this.width,
    this.height,
    this.bytes,
  });
  final String id;
  final String? thumbUrl;
  final int? width, height;
  final Uint8List? bytes;
  factory DirectAttachment.fromJson(ChatJson j) => DirectAttachment(
    id: j['id'] as String,
    thumbUrl: j['thumbUrl'] as String?,
    width: j['width'] as int?,
    height: j['height'] as int?,
  );
}

/// E7 [6]: một tin từ server hoặc đang gửi trên máy.
class DirectMessage {
  const DirectMessage({
    required this.id,
    required this.conversationId,
    required this.senderUid,
    required this.clientMsgId,
    required this.createdAt,
    this.seq,
    this.text,
    this.attachments = const [],
    this.state = DirectSendState.sent,
    this.progress,
    this.files = const [],
  });
  final String id, conversationId, senderUid, clientMsgId;
  final DateTime createdAt;
  final int? seq;
  final String? text;
  final List<DirectAttachment> attachments;
  final DirectSendState state;
  final double? progress;
  final List<(Uint8List, String)> files;
  factory DirectMessage.fromJson(ChatJson j) => DirectMessage(
    id: j['id'] as String,
    conversationId: j['conversationId'] as String,
    senderUid: j['senderUid'] as String,
    clientMsgId: j['clientMsgId'] as String,
    createdAt: DateTime.parse(j['createdAt'] as String),
    seq: j['seq'] as int,
    text: j['text'] as String?,
    attachments: [
      for (final a in (j['attachments'] as List? ?? const []))
        DirectAttachment.fromJson(a as ChatJson),
    ],
  );
  DirectMessage local({DirectSendState? state, double? progress}) =>
      DirectMessage(
        id: id,
        conversationId: conversationId,
        senderUid: senderUid,
        clientMsgId: clientMsgId,
        createdAt: createdAt,
        seq: seq,
        text: text,
        attachments: attachments,
        files: files,
        state: state ?? this.state,
        progress: progress ?? this.progress,
      );
}
