import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_client.dart';
import '../../../core/result/result.dart';

/// E7 [6]: kênh realtime của chat (ADR-0015). Cubit / màn hình chỉ dùng interface này (test thay bằng bản giả).
///
/// Sự kiện server gửi xuống là JSON thô, `type` ∈ `message.new` | `conversation.read` | `typing`
/// (xem mục "Đợt 2" trong `docs/ai-handoff/reports/E7a-chat-core.md`). Gửi tin vẫn đi HTTP.
abstract interface class ChatRealtime {
  /// Sự kiện từ server (đã bỏ `pong`).
  Stream<Map<String, dynamic>> get events;

  /// true khi socket đang mở; false khi rớt (lúc đó cubit tự hỏi lại tin mới bằng HTTP).
  Stream<bool> get connection;
  bool get isConnected;

  /// Mở kết nối (gọi sau khi đăng nhập). Gọi nhiều lần không mở thêm.
  Future<void> start();

  /// Đóng hẳn, không nối lại (đăng xuất).
  Future<void> stop();

  /// Báo "đang gõ" cho bên kia. Server tự bỏ nếu gửi dày hơn 2 s / cuộc.
  void sendTyping(String conversationId);
}

/// E7 [6]: WebSocket thật. Xin vé 1 lần qua HTTP → mở `ws(s)://…/v1/chats/ws?ticket=` → rớt thì nối lại lùi dần
/// 1, 2, 4 … 30 s; vé hỏng (mã đóng 4401) thì xin vé mới. Chạy cả web lẫn điện thoại (không dùng dart:io).
class ChatSocket implements ChatRealtime {
  ChatSocket(
    this._api, {
    WebSocketChannel Function(Uri uri)? connect,
    String? baseUrl,
    this.pingEvery = const Duration(seconds: 25),
    this.maxBackoff = const Duration(seconds: 30),
  }) : _connect = connect ?? WebSocketChannel.connect,
       _baseUrl = baseUrl ?? AppConfig.apiBaseUrl;

  /// Mã server đóng socket khi vé sai / hết hạn / đã dùng (khớp `WS_CLOSE_BAD_TICKET` ở gateway).
  static const badTicketCode = 4401;

  final ApiClient _api;
  final WebSocketChannel Function(Uri) _connect;
  final String _baseUrl;
  final Duration pingEvery;
  final Duration maxBackoff;

  final _events = StreamController<Map<String, dynamic>>.broadcast();
  final _connection = StreamController<bool>.broadcast();

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  Timer? _ping;
  Timer? _retry;
  bool _running = false;
  bool _connected = false;
  bool _connecting = false;
  int _attempt = 0;

  @override
  Stream<Map<String, dynamic>> get events => _events.stream;

  @override
  Stream<bool> get connection => _connection.stream;

  @override
  bool get isConnected => _connected;

  /// `http://host:8080/api` → `ws://host:8080/api/v1/chats/ws?ticket=…`.
  Uri socketUri(String ticket) {
    final base = Uri.parse(_baseUrl);
    final path = '${base.path.replaceAll(RegExp(r'/+$'), '')}/v1/chats/ws';
    return base.replace(scheme: base.scheme == 'https' ? 'wss' : 'ws', path: path, queryParameters: {'ticket': ticket});
  }

  @override
  Future<void> start() async {
    if (_running) return;
    _running = true;
    _attempt = 0;
    await _open();
  }

  @override
  Future<void> stop() async {
    _running = false;
    _retry?.cancel();
    await _close();
  }

  @override
  void sendTyping(String conversationId) => _send({'type': 'typing', 'conversationId': conversationId});

  void _send(Map<String, dynamic> msg) {
    if (_connected) _channel?.sink.add(jsonEncode(msg));
  }

  Future<void> _open() async {
    if (!_running || _connecting || _channel != null) return;
    _connecting = true;
    try {
      final ticket = await _api.post<String>('/v1/chats/ws-ticket', const <String, dynamic>{}, (j) => j['ticket'] as String);
      if (!_running) return;
      final String t;
      switch (ticket) {
        case Ok(:final value):
          t = value;
        case Err():
          return _scheduleRetry();
      }
      final ch = _connect(socketUri(t));
      _channel = ch;
      _sub = ch.stream.listen(_onData, onDone: _onDone, onError: (_) => _onDone(), cancelOnError: true);
      await ch.ready;
      if (!_running || _channel != ch) return;
      _attempt = 0;
      _setConnected(true);
      _ping?.cancel();
      _ping = Timer.periodic(pingEvery, (_) => _send({'type': 'ping'}));
    } catch (_) {
      await _close();
      if (_retry?.isActive != true) _scheduleRetry();
    } finally {
      _connecting = false;
    }
  }

  void _onData(dynamic raw) {
    if (raw is! String) return;
    try {
      final msg = jsonDecode(raw);
      if (msg is Map<String, dynamic> && msg['type'] != 'pong') _events.add(msg);
    } catch (_) {
      // JSON hỏng từ server: bỏ qua, không làm sập app.
    }
  }

  void _onDone() {
    // Đã đóng ở chỗ khác (lỗi lúc mở, stop): không xử lý 2 lần.
    if (_channel == null) return;
    final code = _channel?.closeCode;
    unawaited(_close());
    if (!_running) return;
    // Vé hỏng: xin vé mới ngay 1 lần, không chờ.
    if (code == badTicketCode && _attempt == 0) {
      _attempt = 1;
      unawaited(_open());
      return;
    }
    _scheduleRetry();
  }

  void _scheduleRetry() {
    if (!_running) return;
    _retry?.cancel();
    final secs = min(pow(2, _attempt).toInt(), maxBackoff.inSeconds);
    _attempt++;
    _retry = Timer(Duration(seconds: secs), () => unawaited(_open()));
  }

  Future<void> _close() async {
    _ping?.cancel();
    _ping = null;
    final ch = _channel;
    _channel = null;
    await _sub?.cancel();
    _sub = null;
    _setConnected(false);
    // Không chờ bắt tay đóng: mạng chết thì Future này có thể treo rất lâu.
    if (ch != null) unawaited(ch.sink.close().catchError((_) {}));
  }

  void _setConnected(bool v) {
    if (_connected == v) return;
    _connected = v;
    _connection.add(v);
  }
}
