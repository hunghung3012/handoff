import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../common/common.dart';
import '../../direct_chat/data/chat_socket.dart';

/// C5 [6]: trạng thái 1 lượt trợ lý đang chạy, dựng từ sự kiện WebSocket `assistant.progress` / `assistant.done`
/// (ADR-0017). Chỉ để hiển thị trong lúc chờ: kết quả thật luôn là response HTTP.
///
/// Lọc theo [idKey] (`conversationId` cho chat, `importId` cho nhập vật liệu) + id đang chờ. Lượt đầu tiên thấy sau
/// [begin] là lượt của mình (`turnId`); bỏ sự kiện của lượt khác và `seq` cũ / trùng.
/// C6 [4]: cung cấp [AiTurnState], xoá nội dung tạm ngay khi nhận blocked.
class AssistantTurnController extends ChangeNotifier implements AiTurnState {
  AssistantTurnController(this.realtime, {this.idKey = 'conversationId', DateTime Function()? now, this.onImageEvent})
    : _now = now ?? DateTime.now;

  final ChatRealtime realtime;
  final String idKey;
  /// C5 [5]: tách tiến trình ảnh nền khỏi lượt chat đang nghe trên cùng socket.
  final bool Function(Map<String, dynamic>)? onImageEvent;
  final DateTime Function() _now;
  StreamSubscription<Map<String, dynamic>>? _sub;

  bool _waiting = false;
  String? _id;
  String? _turnId;
  int _seq = 0;
  List<AiStep> _steps = const [];
  String _thinking = '';
  DateTime? _thinkStart;
  int? _thinkSeconds;
  String _text = '';
  Set<String> _pending = const {};
  bool _done = false;
  String? _blockedMessage;

  /// Đang chờ 1 lượt.
  @override
  bool get active => _waiting;

  /// Đã nhận ít nhất 1 sự kiện của lượt đang chờ (chưa có thì màn hình giữ 3 chấm cũ).
  bool get hasEvents => _turnId != null;
  @override
  List<AiStep> get steps => _steps;
  @override
  String get thinking => _thinking;

  /// Số giây đã nghĩ khi phần suy nghĩ xong; null = còn đang nghĩ.
  @override
  int? get thinkingSeconds => _thinkSeconds;
  @override
  String get text => _text;
  @override
  Set<String> get pending => _pending;

  @override
  String? get blockedMessage => _blockedMessage;

  /// Server báo hết lượt (`assistant.done`); response HTTP có thể về sau đó.
  @override
  bool get done => _done;

  /// Nghe sự kiện realtime (socket dùng chung trong DI, không mở socket thứ 2); chưa nối thì nối.
  void attach() {
    _sub ??= realtime.events.listen(_onEvent);
    if (!realtime.isConnected) unawaited(realtime.start());
  }

  /// Bắt đầu chờ 1 lượt của hội thoại / phiên nhập [id]. C5 [8]: null = chưa biết id (lượt đầu khi tải file nhập
  /// vật liệu: id có sau khi POST trả về) → nhận lượt đầu tiên cùng loại ([idKey]) rồi khoá theo id đó.
  void begin(String? id) {
    _reset();
    _waiting = true;
    _id = id;
    notifyListeners();
  }

  /// Hết lượt (response HTTP đã về hoặc lỗi): xoá trạng thái tạm.
  void end() {
    _reset();
    notifyListeners();
  }

  void _reset() {
    _waiting = false;
    _id = null;
    _turnId = null;
    _seq = 0;
    _done = false;
    _blockedMessage = null;
    _clearPreview();
  }

  /// C6 [4]: xoá toàn bộ phần xem trước, giữ định danh và thứ tự sự kiện của lượt.
  void _clearPreview() {
    _steps = const [];
    _thinking = '';
    _thinkStart = null;
    _thinkSeconds = null;
    _text = '';
    _pending = const {};
  }

  void _onEvent(Map<String, dynamic> e) {
    if (onImageEvent?.call(e) ?? false) return;
    final type = e['type'];
    final id = e[idKey];
    if (!_waiting || type is! String || !type.startsWith('assistant.') || id is! String) return;
    if (_id != null && id != _id) return;
    final turn = e['turnId'];
    if (turn is! String) return;
    _turnId ??= turn;
    if (turn != _turnId) return;
    _id = id;
    if (type == 'assistant.done') {
      _done = true;
      _closeThinking();
      return notifyListeners();
    }
    final seq = e['seq'];
    final ev = e['event'];
    if (type != 'assistant.progress' || seq is! int || seq <= _seq || ev is! Map) return;
    _seq = seq;
    _apply(Map<String, dynamic>.from(ev));
    notifyListeners();
  }

  /// C6 [4]: sau blocked chỉ chờ assistant.done và kết quả HTTP.
  void _apply(Map<String, dynamic> ev) {
    if (_blockedMessage != null) return;
    switch (ev['type']) {
      case 'blocked':
        _clearPreview();
        final message = ev['message'];
        _blockedMessage = message is String && message.trim().isNotEmpty
            ? message
            : 'Yêu cầu này nằm ngoài phạm vi hỗ trợ.';
      case 'thinking':
        _thinkStart ??= _now();
        _thinkSeconds = null;
        _thinking += '${ev['delta'] ?? ''}';
      case 'text':
        _closeThinking();
        _text += '${ev['delta'] ?? ''}';
      case 'pending':
        _closeThinking();
        if (ev['block'] case final String b) _pending = {..._pending, b};
      case 'status':
        final key = '${ev['key']}';
        final step = AiStep(
          key: key,
          text: '${ev['text'] ?? ''}',
          done: ev['state'] == 'done',
          detail: ev['detail'] as String?,
        );
        final i = _steps.indexWhere((s) => s.key == key);
        _steps = i < 0 ? [..._steps, step] : [..._steps.take(i), step, ..._steps.skip(i + 1)];
    }
  }

  /// Phần suy nghĩ coi như xong khi model bắt đầu trả lời (chữ / khối) hoặc hết lượt.
  void _closeThinking() {
    if (_thinkStart != null && _thinkSeconds == null) {
      _thinkSeconds = _now().difference(_thinkStart!).inSeconds.clamp(1, 1 << 20);
    }
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }
}
