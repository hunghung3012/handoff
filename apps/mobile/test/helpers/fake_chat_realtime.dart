// E7 [6]: kênh realtime giả cho test cubit / màn chat: test tự đẩy sự kiện, đọc typing đã gửi.
import 'dart:async';

import 'package:handoff_mobile/src/features/direct_chat/data/chat_socket.dart';

class FakeChatRealtime implements ChatRealtime {
  final _events = StreamController<Map<String, dynamic>>.broadcast();
  final _connection = StreamController<bool>.broadcast();
  bool _connected = false;

  /// conversationId của các lần `sendTyping`.
  final typingSent = <String>[];
  int starts = 0;
  int stops = 0;

  @override
  Stream<Map<String, dynamic>> get events => _events.stream;
  @override
  Stream<bool> get connection => _connection.stream;
  @override
  bool get isConnected => _connected;

  @override
  Future<void> start() async {
    starts++;
    setConnected(true);
  }

  @override
  Future<void> stop() async {
    stops++;
    setConnected(false);
  }

  @override
  void sendTyping(String conversationId) => typingSent.add(conversationId);

  /// Giả server đẩy 1 sự kiện (vd. `{'type': 'message.new', 'conversationId': …, 'message': {...}}`).
  void emit(Map<String, dynamic> event) => _events.add(event);

  /// Giả mất / có lại kết nối.
  void setConnected(bool v) {
    _connected = v;
    _connection.add(v);
  }
}
