import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/core/session/session_cubit.dart';
import 'package:handoff_mobile/src/features/direct_chat/data/chat_socket.dart';
import 'package:handoff_mobile/src/core/di/injector.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'helpers/fake_api.dart';

/// Kênh giả: test đẩy tin bằng [push], đọc tin app gửi ở [sent], đóng từ phía server với mã.
class _FakeChannel implements WebSocketChannel {
  _FakeChannel(this.uri);
  final Uri uri;
  final _in = StreamController<dynamic>();
  final sent = <dynamic>[];
  int? _closeCode;

  void push(Object msg) => _in.add(msg);
  void closeFromServer(int code) {
    _closeCode = code;
    _in.close();
  }

  @override
  Stream<dynamic> get stream => _in.stream;
  @override
  WebSocketSink get sink => _Sink(sent);
  @override
  Future<void> get ready => Future.value();
  @override
  int? get closeCode => _closeCode;
  @override
  String? get closeReason => null;
  @override
  String? get protocol => null;
  // cast / pipe / transform… ChatSocket không dùng.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sink implements WebSocketSink {
  _Sink(this.sent);
  final List<dynamic> sent;
  @override
  void add(dynamic data) => sent.add(data);
  @override
  void addError(Object error, [StackTrace? stackTrace]) {}
  @override
  Future<void> addStream(Stream<dynamic> stream) => stream.forEach(add);
  @override
  Future<void> close([int? closeCode, String? closeReason]) async {}
  @override
  Future<void> get done => Future.value();
}

/// E7 [6]: ChatSocket xin vé, mở đúng URL, chuyển sự kiện, nối lại khi vé hỏng.
void main() {
  late FakeApi api;
  final channels = <_FakeChannel>[];
  var ticketNo = 0;

  setUp(() async {
    channels.clear();
    ticketNo = 0;
    api = await bootWithFakeApi({'POST /v1/chats/ws-ticket': (_) => {'ticket': 't${++ticketNo}', 'expiresInS': 30}});
  });
  tearDown(() => getIt<SessionCubit>().close());

  ChatSocket socket() => ChatSocket(
    api,
    baseUrl: 'https://api.example.com/',
    connect: (uri) {
      final c = _FakeChannel(uri);
      channels.add(c);
      return c;
    },
  );

  test('URL ws(s) đúng, nhận sự kiện (bỏ pong), gửi typing', () async {
    final s = socket();
    final got = <Map<String, dynamic>>[];
    s.events.listen(got.add);
    await s.start();
    expect(s.isConnected, isTrue);
    expect(channels.single.uri.toString(), 'wss://api.example.com/v1/chats/ws?ticket=t1');

    channels.single.push(jsonEncode({'type': 'pong'}));
    channels.single.push(jsonEncode({'type': 'typing', 'conversationId': 'c1', 'uid': 'kh1'}));
    channels.single.push('không phải json');
    await pumpEventQueue();
    expect(got, [
      {'type': 'typing', 'conversationId': 'c1', 'uid': 'kh1'},
    ]);

    s.sendTyping('c1');
    await pumpEventQueue();
    expect(jsonDecode(channels.single.sent.single as String), {'type': 'typing', 'conversationId': 'c1'});
    await s.stop();
    expect(s.isConnected, isFalse);
  });

  test('vé hỏng (4401) → xin vé mới và nối lại ngay', () async {
    final s = socket();
    final states = <bool>[];
    s.connection.listen(states.add);
    await s.start();
    channels.single.closeFromServer(ChatSocket.badTicketCode);
    await pumpEventQueue();
    expect(channels, hasLength(2));
    expect(channels.last.uri.queryParameters['ticket'], 't2');
    expect(s.isConnected, isTrue);
    expect(states, [true, false, true]);
    await s.stop();
  });
}
