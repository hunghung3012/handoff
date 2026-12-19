import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/result/result.dart';
import '../data/chat_socket.dart';
import '../data/direct_chat_repository.dart';
import '../domain/direct_chat.dart';

/// E7 [6]: trạng thái một cuộc chat, gồm tin cục bộ đang gửi.
class DirectChatState {
  const DirectChatState({
    this.messages = const [],
    this.loading = true,
    this.hasMore = false,
    this.loadingOlder = false,
    this.typing = false,
    this.peerRead = 0,
    this.error,
  });
  final List<DirectMessage> messages;
  final bool loading, hasMore, loadingOlder, typing;
  final int peerRead;
  final String? error;
}

class DirectChatCubit extends Cubit<DirectChatState> {
  DirectChatCubit(this.repo, this.realtime, this.chat, this.uid)
    : super(DirectChatState(peerRead: chat.peerLastReadSeq));
  final DirectChatRepository repo;
  final ChatRealtime realtime;
  final DirectChatSummary chat;
  final String uid;
  StreamSubscription? _events, _connection;
  Timer? _poll, _typingEnd, _readTimer;
  DateTime? _lastTyping;
  int _readSeq = 0;
  bool _catchingUp = false;
  bool _closing = false;
  final _uploaded = <String, List<String>>{};

  void _set({
    List<DirectMessage>? messages,
    bool? loading,
    bool? hasMore,
    bool? loadingOlder,
    bool? typing,
    int? peerRead,
    String? error,
  }) {
    if (isClosed) return;
    emit(
      DirectChatState(
        messages: messages ?? state.messages,
        loading: loading ?? state.loading,
        hasMore: hasMore ?? state.hasMore,
        loadingOlder: loadingOlder ?? state.loadingOlder,
        typing: typing ?? state.typing,
        peerRead: peerRead ?? state.peerRead,
        error: error,
      ),
    );
  }

  Future<void> open() async {
    _events = realtime.events.listen(_event);
    _connection = realtime.connection.listen((connected) {
      if (_closing) return;
      _poll?.cancel();
      _poll = null;
      if (connected) {
        _catchUp();
      } else {
        _startPoll();
      }
    });
    if (!realtime.isConnected) _startPoll();
    await load();
  }

  void _startPoll() {
    if (_closing) return;
    _poll ??= Timer.periodic(const Duration(seconds: 5), (_) => _catchUp());
  }

  Future<void> load() async {
    _set(loading: true);
    final r = await repo.messages(chat.id);
    if (isClosed) return;
    r.when(
      ok: (p) {
        final pending = state.messages.where(
          (m) => !p.items.any(
            (x) =>
                x.id == m.id ||
                (x.senderUid == m.senderUid && x.clientMsgId == m.clientMsgId),
          ),
        );
        _set(
          messages: [...p.items, ...pending],
          loading: false,
          hasMore: p.hasMore,
        );
        _markRead();
      },
      err: (e) => _set(loading: false, error: e.message),
    );
  }

  Future<void> older() async {
    final seqs = state.messages.map((m) => m.seq).whereType<int>();
    if (state.loadingOlder || !state.hasMore || seqs.isEmpty) return;
    _set(loadingOlder: true);
    final r = await repo.messages(chat.id, before: seqs.first);
    if (isClosed) return;
    r.when(
      ok: (p) => _set(
        messages: [
          ...p.items.where((m) => !state.messages.any((x) => x.id == m.id)),
          ...state.messages,
        ],
        hasMore: p.hasMore,
        loadingOlder: false,
      ),
      err: (e) => _set(loadingOlder: false, error: e.message),
    );
  }

  Future<void> _catchUp() async {
    if (state.loading || isClosed || _catchingUp) return;
    _catchingUp = true;
    try {
      var seq = state.messages.map((m) => m.seq ?? 0).fold(0, max);
      while (!isClosed) {
        final r = await repo.messages(chat.id, after: seq);
        if (isClosed || r is! Ok<({List<DirectMessage> items, bool hasMore})>) {
          return;
        }
        final page = r.value;
        for (final m in page.items) {
          _merge(m);
        }
        if (!page.hasMore || page.items.isEmpty || page.items.last.seq! <= seq) {
          return;
        }
        seq = page.items.last.seq!;
      }
    } finally {
      _catchingUp = false;
    }
  }

  void _merge(DirectMessage m) {
    final list =
        state.messages
            .where(
              (x) =>
                  x.id != m.id &&
                  !(x.senderUid == m.senderUid &&
                      x.clientMsgId == m.clientMsgId),
            )
            .toList()
          ..add(m);
    // Tin chưa có seq (đang gửi / lỗi) xếp cuối. Không dùng hằng 64-bit: Flutter web (JS) không biểu diễn được.
    list.sort((a, b) {
      final (x, y) = (a.seq, b.seq);
      if (x == null || y == null) return x == null ? (y == null ? 0 : 1) : -1;
      return x.compareTo(y);
    });
    _set(messages: list, typing: m.senderUid == uid ? state.typing : false);
    if (m.senderUid != uid) _markRead();
  }

  void _event(Map<String, dynamic> e) {
    if (e['conversationId'] != chat.id) return;
    switch (e['type']) {
      case 'message.new':
        _merge(DirectMessage.fromJson(e['message'] as ChatJson));
      case 'conversation.read':
        if (e['uid'] != uid) _set(peerRead: e['lastReadSeq'] as int);
      case 'typing':
        if (e['uid'] == uid) return;
        _set(typing: true);
        _typingEnd?.cancel();
        _typingEnd = Timer(
          const Duration(seconds: 5),
          () => _set(typing: false),
        );
    }
  }

  void _markRead() {
    final seq = state.messages.map((m) => m.seq ?? 0).fold(0, max);
    if (seq <= _readSeq) return;
    _readTimer?.cancel();
    _readTimer = Timer(const Duration(seconds: 1), () async {
      final r = await repo.read(chat.id, seq);
      if (r is Ok<int>) _readSeq = max(_readSeq, r.value);
    });
  }

  void typing() {
    final now = DateTime.now();
    if (_lastTyping == null ||
        now.difference(_lastTyping!) >= const Duration(seconds: 3)) {
      _lastTyping = now;
      realtime.sendTyping(chat.id);
    }
  }

  Future<void> send({
    String? text,
    List<(Uint8List, String)> files = const [],
  }) async {
    final body = text?.trim();
    if ((body == null || body.isEmpty) && files.isEmpty) return;
    if ((body?.length ?? 0) > 4000 || files.length > 10) {
      _set(error: 'Tin tối đa 4000 ký tự và 10 ảnh');
      return;
    }
    final random = Random.secure();
    final id = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final m = DirectMessage(
      id: id,
      conversationId: chat.id,
      senderUid: uid,
      clientMsgId: id,
      createdAt: DateTime.now(),
      text: body,
      files: files,
      state: DirectSendState.sending,
    );
    _set(messages: [...state.messages, m]);
    await _deliver(m);
  }

  void _replace(DirectMessage m) => _set(
    messages: [
      for (final x in state.messages)
        if (x.clientMsgId == m.clientMsgId) m else x,
    ],
  );

  Future<void> retry(DirectMessage m) async {
    if (m.state != DirectSendState.failed) return;
    _replace(m.local(state: DirectSendState.sending));
    await _deliver(m);
  }

  Future<void> _deliver(DirectMessage m) async {
    var ids = _uploaded[m.clientMsgId] ?? const <String>[];
    if (m.files.isNotEmpty && ids.isEmpty) {
      final r = await repo.upload(
        chat.id,
        m.files,
        onProgress: (p) {
          if (!isClosed) {
            _replace(m.local(state: DirectSendState.sending, progress: p));
          }
        },
      );
      if (isClosed) return;
      if (r is Err<List<DirectAttachment>>) {
        _replace(m.local(state: DirectSendState.failed));
        return;
      }
      ids = [for (final a in (r as Ok<List<DirectAttachment>>).value) a.id];
      _uploaded[m.clientMsgId] = ids;
    }
    final r = await repo.send(
      chat.id,
      m.clientMsgId,
      text: m.text,
      attachmentIds: ids,
    );
    if (isClosed) return;
    r.when(
      ok: (saved) {
        _uploaded.remove(m.clientMsgId);
        _merge(saved);
      },
      err: (_) {
        if (state.messages.any(
          (x) => x.clientMsgId == m.clientMsgId && x.seq == null,
        )) {
          _replace(m.local(state: DirectSendState.failed));
        }
      },
    );
  }

  @override
  Future<void> close() async {
    _closing = true;
    _poll?.cancel();
    _typingEnd?.cancel();
    _readTimer?.cancel();
    await _events?.cancel();
    await _connection?.cancel();
    return super.close();
  }
}
