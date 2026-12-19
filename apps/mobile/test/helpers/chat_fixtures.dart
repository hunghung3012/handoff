// E7 [6]: dữ liệu cuộc chat và tin cho test.
Map<String, dynamic> chatSummary({bool hasAccount = true, int unread = 1}) => {
  'id': 'ch1',
  'clientId': 'c1',
  'contractorId': 'tho1',
  'peer': {
    'name': 'Anh Nam',
    'phone': '+84912345678',
    'hasAccount': hasAccount,
  },
  'projects': [
    {'id': 'p1', 'name': 'Nhà phố'},
  ],
  'lastMessage': {
    'seq': 2,
    'preview': 'Tin mới',
    'createdAt': '2026-12-18T09:00:00Z',
  },
  'unread': unread,
  'myLastReadSeq': 1,
  'peerLastReadSeq': 0,
};

Map<String, dynamic> chatMessage(
  int seq, {
  String sender = 'kh1',
  String? text,
  String? clientMsgId,
}) => {
  'id': 'm$seq',
  'conversationId': 'ch1',
  'senderUid': sender,
  'clientMsgId': clientMsgId ?? 'client$seq',
  'seq': seq,
  'text': text ?? 'Tin $seq',
  'attachments': <Object>[],
  'createdAt': seq == 1 ? '2026-12-17T09:00:00Z' : '2026-12-18T09:00:00Z',
};
