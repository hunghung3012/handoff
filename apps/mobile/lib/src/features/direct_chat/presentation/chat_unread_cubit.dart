import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/chat_socket.dart';
import '../data/direct_chat_repository.dart';
import '../domain/direct_chat.dart';

/// E7 [6]: số chưa đọc và tóm tắt cuộc chat cho thanh dưới và danh sách.
class ChatUnreadState {
  const ChatUnreadState({
    this.chats = const {},
    this.loading = false,
    this.error,
  });
  final Map<String, DirectChatSummary> chats;
  final bool loading;
  final String? error;
  int get total => chats.values.fold(0, (n, c) => n + c.unread);
}

/// G4 [8]: dùng một kết nối cho số chưa đọc và thông báo thanh toán suốt phiên đăng nhập.
class ChatUnreadCubit extends Cubit<ChatUnreadState> {
  ChatUnreadCubit(this.repo, this.realtime) : super(const ChatUnreadState());
  final DirectChatRepository repo;
  final ChatRealtime realtime;
  final _payments = StreamController<ChatPayment>.broadcast();
  Stream<ChatPayment> get payments => _payments.stream;
  StreamSubscription? _events, _connection;
  Timer? _poll;
  String? _uid;
  String? _sessionUid;
  int _generation = 0;

  /// G4 [8]: giữ socket khi context.go thay trang chủ bằng dự án, đóng khi hết phiên.
  Future<void> setSession(String? uid) {
    _sessionUid = uid;
    return uid == null ? stop() : start(uid);
  }

  Future<void> start(String uid) async {
    if (_uid == uid) return;
    if (_uid != null) await _disconnect();
    if (isClosed) return;
    _uid = uid;
    _events = realtime.events.listen(_event);
    _connection = realtime.connection.listen((connected) {
      _poll?.cancel();
      if (!connected) {
        _poll = Timer.periodic(const Duration(seconds: 30), (_) => refresh());
      }
      if (connected) refresh();
    });
    await realtime.start();
    if (_uid != uid) return;
    await refresh();
    if (_uid == uid && !realtime.isConnected) {
      _poll ??= Timer.periodic(const Duration(seconds: 30), (_) => refresh());
    }
  }

  Future<void> refresh() async {
    if (_uid == null) return;
    final generation = ++_generation;
    if (state.chats.isEmpty) emit(const ChatUnreadState(loading: true));
    final r = await repo.list();
    if (isClosed || generation != _generation || _uid == null) return;
    r.when(
      ok: (items) =>
          emit(ChatUnreadState(chats: {for (final c in items) c.id: c})),
      err: (e) => emit(ChatUnreadState(chats: state.chats, error: e.message)),
    );
  }

  /// G4 [8]: báo cả tin đầu tiên của cuộc chưa có trong danh sách, không phát lại từ lịch sử HTTP.
  void _event(Map<String, dynamic> e) {
    final id = e['conversationId'] as String?;
    final c = state.chats[id];
    final m = e['type'] == 'message.new' ? DirectMessage.fromJson(e['message'] as ChatJson) : null;
    if (m != null && (c?.lastSeq ?? 0) >= m.seq!) return;
    if (m?.payment case final payment?) _payments.add(payment);
    if (c == null) {
      refresh();
      return;
    }
    final next = Map<String, DirectChatSummary>.of(state.chats);
    if (m != null) {
      final unread = m.senderUid != _uid && m.seq! > c.myLastReadSeq
          ? c.unread + 1
          : c.unread;
      next[id!] = c.withRead(
        unread: unread,
        lastSeq: m.seq,
        lastAt: m.createdAt,
        preview: m.text?.isNotEmpty == true
            ? m.text
            : (m.attachments.length == 1
                  ? '[Ảnh]'
                  : '[${m.attachments.length} ảnh]'),
      );
    } else if (e['type'] == 'conversation.read') {
      final seq = e['lastReadSeq'] as int;
      next[id!] = e['uid'] == _uid
          ? c.withRead(
              mine: seq,
              unread: (c.lastSeq ?? 0) <= seq ? 0 : c.unread,
            )
          : c.withRead(peer: seq);
    } else {
      return;
    }
    emit(ChatUnreadState(chats: next));
  }

  Future<void> stop() async {
    if (_sessionUid != null) return;
    await _disconnect();
  }

  /// G4 [8]: ngắt kết nối và xoá số chưa đọc trước khi đổi tài khoản.
  Future<void> _disconnect() async {
    if (_uid == null) return;
    _generation++;
    _uid = null;
    _poll?.cancel();
    _poll = null;
    final events = _events;
    final connection = _connection;
    _events = _connection = null;
    if (!isClosed) emit(const ChatUnreadState());
    await Future.wait([?events?.cancel(), ?connection?.cancel(), realtime.stop()]);
  }

  @override
  Future<void> close() async {
    await _disconnect();
    await _payments.close();
    return super.close();
  }
}
