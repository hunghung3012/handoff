import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:image_picker/image_picker.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/photos/project_photos_repository.dart';
import '../../../core/result/result.dart';
import '../../direct_chat/data/chat_socket.dart';
import '../data/assistant_repository.dart';
import '../domain/assistant.dart';
import 'assistant_turn_controller.dart';
import 'proposal_editor_screen.dart';

part 'widgets/chat_widgets.dart';
part 'widgets/history_sheet.dart';

/// Gợi ý bắt đầu (app cũ: "Getting started, try these").
const _starters = [
  ('Gợi ý cả nhà', 'Gợi ý vật liệu hoàn thiện cho các khu vực đã đo của dự án này.'),
  ('Theo tên vật liệu', 'Tôi muốn dùng gạch 60x60 vân đá sáng, tìm sản phẩm phù hợp.'),
  ('Phòng ẩm, WC', 'Gợi ý vật liệu chống trơn, chịu ẩm cho WC và khu ướt.'),
  ('Tiết kiệm', 'Phân khúc tiết kiệm, ưu tiên vật liệu bền, dễ thi công.'),
];

/// Mở chat AI của dự án; trả về danh sách vật liệu khi thợ bấm "Áp vào dự toán".
Future<List<ProposalLine>?> openAssistantChat(BuildContext context, String projectId, {String? location}) =>
    Navigator.of(context).push<List<ProposalLine>>(
      MaterialPageRoute(
        builder: (_) => AssistantChatScreen(projectId: projectId, location: location),
      ),
    );

/// C5 (thợ): chat AI gợi ý vật liệu. C6 [6]: dùng bộ khung chat AI chung (`common/widgets/ai/chat/`) như màn nhập
/// vật liệu qua AI: bong bóng có avatar, câu hỏi trong bong bóng (chip chọn, "Khác…" gõ ở ô chat dưới cùng, nút
/// "Gửi trả lời (x/y)"), lượt đang chạy, thẻ kết quả "Xem danh sách", dòng 📍 vị trí + 📎 ảnh ở ô nhập.
/// Lịch sử: mở lại cuộc chat gần nhất của dự án (gateway lưu); nút đồng hồ mở danh sách cuộc cũ / cuộc mới.
/// AI không ra số tiền (AGENTS.md luật 4): thẻ chỉ đếm vật liệu, tiền do estimator tính khi áp vào dự toán.
class AssistantChatScreen extends StatefulWidget {
  const AssistantChatScreen({
    super.key,
    required this.projectId,
    this.conversationId,
    this.location,
    this.repo,
    this.tasks,
    this.pickImage,
    this.realtime,
  });
  final String projectId;

  /// Mở đúng hội thoại này; null = mở cuộc gần nhất của dự án (chưa có thì tạo khi gửi tin đầu).
  final String? conversationId;

  /// Địa chỉ công trình (dòng 📍 trên ô nhập như app cũ).
  final String? location;
  final AssistantRepository? repo;
  final BackgroundTasks? tasks;

  /// Test truyền hàm giả; mặc định image_picker.
  final Future<(List<int>, String)?> Function()? pickImage;

  /// C5 [6]: kênh realtime nhận tiến trình lượt AI; mặc định socket dùng chung trong DI.
  final ChatRealtime? realtime;

  @override
  State<AssistantChatScreen> createState() => _AssistantChatScreenState();
}

class _AssistantChatScreenState extends State<AssistantChatScreen> {
  late final _repo = widget.repo ?? getIt<AssistantRepository>();
  late final _tasks = widget.tasks ?? getIt<BackgroundTasks>();
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  Conversation? _c;

  /// Các cuộc chat của dự án (mới nhất trước), cho nút lịch sử.
  List<Conversation> _history = const [];
  bool _typing = false;
  bool _loading = true;

  /// Tin của thợ đang gửi (hiện ngay, trước khi AI trả lời).
  ChatMessage? _pending;

  /// C5 [6]: tin AI vừa thay bubble tạm (hiện dần).
  String? _arrivedId;

  /// C6 [6]: đáp án đang chọn cho câu hỏi của tin AI cuối (theo id câu), kể cả câu tự gõ qua "Khác…".
  final Map<String, Set<String>> _answers = {};

  /// C6 [6]: câu đang trả lời "Khác…" ở ô nhập.
  String? _otherFor;

  /// C5 [6]: lượt AI đang chạy (bước, suy nghĩ, chữ, khối sắp có) từ WebSocket.
  late final _turn = AssistantTurnController(widget.realtime ?? getIt<ChatRealtime>());

  @override
  void initState() {
    super.initState();
    _input.addListener(() => setState(() {}));
    _turn
      ..attach()
      ..addListener(_onTurn);
    _init();
  }

  @override
  void dispose() {
    _turn
      ..removeListener(_onTurn)
      ..dispose();
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Bubble tạm cao lên: chỉ cuộn theo khi người dùng đang ở cuối danh sách.
  void _onTurn() {
    if (!mounted) return;
    final atEnd = !_scroll.hasClients || _scroll.position.pixels >= _scroll.position.maxScrollExtent - 48;
    setState(() {});
    if (atEnd) _toBottom(jump: true);
  }

  Future<void> _init() async {
    if (widget.conversationId != null) {
      await _open(widget.conversationId!);
      unawaited(_loadHistory());
      return;
    }
    await _loadHistory();
    if (!mounted) return;
    setState(() {
      _c = _history.firstOrNull;
      _loading = false;
    });
    _toBottom(jump: true);
  }

  Future<void> _loadHistory() async {
    final r = await _repo.list(widget.projectId);
    if (!mounted) return;
    r.when(ok: (v) => setState(() => _history = v), err: (e) => context.toast(e.message));
  }

  Future<void> _open(String id) async {
    setState(() => _loading = true);
    final r = await _repo.get(id);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (r case Ok(:final value)) _c = value;
      _clearAnswers();
    });
    if (r case Err(:final error)) context.toast(error.message);
    _toBottom(jump: true);
  }

  void _newConversation() => setState(() {
    _c = null;
    _pending = null;
    _input.clear();
    _clearAnswers();
  });

  void _clearAnswers() {
    _answers.clear();
    _otherFor = null;
  }

  Future<void> _showHistory() async {
    unawaited(_loadHistory());
    final picked = await HistorySheet.show(context, conversations: _history, currentId: _c?.id);
    if (picked == null || !mounted) return;
    if (picked == HistorySheet.newChat) return _newConversation();
    await _open(picked);
  }

  void _toBottom({bool jump = false}) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!_scroll.hasClients) return;
    final end = _scroll.position.maxScrollExtent;
    jump
        ? _scroll.jumpTo(end)
        : _scroll.animateTo(end, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  });

  /// Chạy 1 thao tác đổi hội thoại; thành công thì thay bản hiện có. Lỗi: báo + giữ nguyên.
  Future<bool> _apply(Future<Result<Conversation>> Function() call, {bool typing = true}) async {
    setState(() => _typing = typing);
    _toBottom();
    final r = await call();
    if (!mounted) return false;
    setState(() {
      _typing = false;
      _pending = null;
      if (r case Ok(:final value)) {
        _c = value;
        _clearAnswers();
        _history = [
          value,
          for (final h in _history)
            if (h.id != value.id) h,
        ];
      }
    });
    if (r case Err(:final error)) context.toast(error.message);
    _toBottom();
    return r is Ok;
  }

  Future<String?> _ensureConversation() async {
    if (_c != null) return _c!.id;
    final r = await _repo.create(widget.projectId);
    if (!mounted) return null;
    switch (r) {
      case Ok(:final value):
        return (_c = value).id;
      case Err(:final error):
        context.toast(error.message);
        return null;
    }
  }

  Future<void> _send({String? text, String? photoId, AttachedPhoto? photo, String? event}) async {
    if (_typing) return;
    final t = text?.trim();
    if ((t == null || t.isEmpty) && photoId == null && event == null) return;
    _input.clear();
    setState(() => _pending = ChatMessage(id: 'pending', isUser: true, text: t, photo: photo, event: event));
    _toBottom();
    final id = await _ensureConversation();
    if (id == null) return setState(() => _pending = null);
    _turn.begin(id);
    await _apply(() => _repo.send(id, text: t, photoId: photoId, event: event));
    if (!mounted) return;
    final live = _turn.hasEvents;
    _turn.end();
    if (live) setState(() => _arrivedId = _c?.messages.lastOrNull?.id);
  }

  Future<void> _attach() async {
    final picked = widget.pickImage != null
        ? await widget.pickImage!()
        : await () async {
            final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600);
            return f == null ? null : (await f.readAsBytes(), f.name);
          }();
    if (picked == null || !mounted) return;
    final up = await _tasks.run(
      'Tải ảnh vật liệu',
      (onProgress) => getIt<ProjectPhotosRepository>().upload(
        widget.projectId,
        kind: 'survey',
        bytes: picked.$1,
        filename: picked.$2,
        onProgress: onProgress,
      ),
    );
    if (!mounted) return;
    if (up case Ok(:final value)) {
      final text = _input.text.trim();
      await _send(text: text.isEmpty ? 'Tìm vật liệu giống ảnh này' : text, photoId: value.id, photo: value);
    }
  }

  /// "Xem danh sách" trên thẻ kết quả (app cũ: Review estimate): màn xem / sửa, rồi làm việc thợ chọn ở đó.
  Future<void> _review() async {
    final c = _c;
    if (c == null) return;
    final res = await Navigator.of(context).push<ProposalEditorResult>(
      MaterialPageRoute(
        builder: (_) => ProposalEditorScreen(
          projectId: widget.projectId,
          lines: c.proposal,
          readOnly: c.finalized,
          showActions: !c.finalized,
        ),
      ),
    );
    if (res == null || !mounted) return;
    if (res.changed && !await _apply(() => _repo.setProposal(c.id, res.lines), typing: false)) return;
    if (!mounted) return;
    switch (res.action) {
      case ProposalAction.save:
        break;
      case ProposalAction.apply:
        Navigator.of(context).pop(_c!.proposal);
      case ProposalAction.image:
        await _apply(() => _repo.image(c.id));
      case ProposalAction.finalize:
        await _finalize();
    }
  }

  Future<void> _finalize() async {
    final c = _c;
    if (c == null) return;
    var ok = false;
    await showDialog<void>(
      context: context,
      builder: (_) => AppCupertinoAlertDialog(
        title: 'Chốt gửi khách?',
        content:
            'Khách của dự án sẽ xem được danh sách vật liệu và ảnh minh hoạ. Sau khi chốt không chat tiếp trong '
            'cuộc này (mở cuộc mới nếu cần gợi ý lại).',
        submitButtonTitle: 'Chốt',
        onSubmit: () => ok = true,
      ),
    );
    if (ok) await _apply(() => _repo.finalize(c.id), typing: false);
  }

  /// Câu hỏi của tin AI cuối còn trả lời được (không đang chạy, cuộc chưa chốt).
  List<Question> get _liveQuestions {
    final c = _c;
    if (c == null || c.finalized || _typing || _pending != null) return const [];
    final last = c.messages.lastOrNull;
    if (last == null || last.isUser) return const [];
    return [
      for (final x in last.contents)
        if (x is InquiryContent) ...x.questions,
    ];
  }

  static bool _instant(Question q) => q.id == 'confirm_brief' || q.id == 'image';

  /// Ô nhập: đang "Khác…" thì ghi trả lời cho câu đó (chưa gửi); còn lại gửi tin tự do.
  void _submit(String text) {
    final t = text.trim();
    final q = _liveQuestions.where((q) => q.id == _otherFor).firstOrNull;
    if (q == null) {
      _send(text: t);
      return;
    }
    setState(() {
      // Câu chọn nhiều giữ các lựa chọn có sẵn, thay câu tự gõ cũ; câu chọn 1 chỉ còn câu tự gõ.
      final keep = q.multi ? (_answers[q.id] ?? const <String>{}).where(q.options.contains).toSet() : <String>{};
      if (t.isNotEmpty) keep.add(t);
      if (keep.isEmpty) {
        _answers.remove(q.id);
      } else {
        _answers[q.id] = keep;
      }
      _otherFor = null;
    });
    _input.clear();
  }

  /// Gửi 1 tin, mỗi câu thường 1 dòng "câu hỏi đáp án" (chưa chọn thì "(chưa trả lời)") như C5 [4].
  void _sendAnswers(List<Question> qs) {
    final lines = [
      for (final q in qs)
        if (!_instant(q))
          switch (_answers[q.id]) {
            final a? when a.isNotEmpty => '${q.text} ${a.join(', ')}',
            _ => '${q.text} (chưa trả lời)',
          },
    ];
    if (lines.isNotEmpty) _send(text: lines.join('\n'));
  }

  List<Widget> _questionBlocks(List<Question> questions, {required bool live}) {
    final regular = questions.where((q) => !_instant(q)).toList();
    final answered = regular.where((q) => _answers[q.id]?.isNotEmpty ?? false).length;
    return [
      for (final q in questions)
        AiQuestionBlock(
          key: ValueKey('q-${q.id}'),
          text: q.text,
          options: q.options,
          multi: q.multi,
          selected: live ? (_answers[q.id] ?? const {}) : const {},
          onChanged: !live
              ? null
              : _instant(q)
              // Xác nhận yêu cầu / ảnh: bấm là gửi ngay.
              ? (v) => v.isEmpty ? null : _send(text: v.first)
              : (v) => setState(() {
                  if (v.isEmpty) {
                    _answers.remove(q.id);
                  } else {
                    _answers[q.id] = v;
                  }
                  if (_otherFor == q.id) _otherFor = null;
                }),
          onOther: live && !_instant(q)
              ? () {
                  setState(() => _otherFor = q.id);
                  _input.text =
                      (_answers[q.id] ?? const <String>{}).where((v) => !q.options.contains(v)).firstOrNull ?? '';
                  _focus.requestFocus();
                }
              : null,
          otherActive: live && _otherFor == q.id,
        ),
      if (live && regular.isNotEmpty)
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            key: const Key('answer-submit'),
            style: FilledButton.styleFrom(backgroundColor: ColorName.primary),
            onPressed: answered == 0 ? null : () => _sendAnswers(questions),
            icon: Icon(Icons.send_rounded, size: 16.sp),
            label: Text('Gửi trả lời ($answered/${regular.length})'),
          ),
        ),
    ];
  }

  Widget _message(ChatMessage m, {required bool latest, required bool currentResult}) {
    if (m.isUser) {
      return AiMessageBubble(
        key: ValueKey(m.id),
        fromUser: true,
        text: m.text ?? _eventText[m.event] ?? '',
        children: [if (m.photo case final p?) _UserPhoto(photo: p)],
      );
    }
    final live = latest && !_typing && !(_c?.finalized ?? false);
    final texts = [
      for (final x in m.contents)
        if (x is TextContent) x.text,
    ];
    final inside = <Widget>[];
    final cards = <Widget>[];
    for (final x in m.contents) {
      switch (x) {
        case TextContent():
          break;
        case ObservationContent(:final text):
          inside.add(
            AppText(
              'Ảnh: $text',
              textColor: ColorName.gray77,
              fontStyle: FontStyle.italic,
              textAlign: TextAlign.left,
              maxLines: null,
            ),
          );
        case InquiryContent(:final questions):
          inside.addAll(_questionBlocks(questions, live: live));
        case ImageOfferContent(:final options) when live:
          inside.add(
            _ImageOffer(
              options: options,
              onPick: (yes) => yes ? _apply(() => _repo.image(_c!.id)) : _send(event: 'image_declined'),
            ),
          );
        case ImageOfferContent():
          break;
        case ImageContent(:final image, :final caption, :final placeholder):
          inside.add(_GeneratedImage(image: image, caption: caption, placeholder: placeholder));
        case MaterialsContent(:final items, :final dropped):
          cards.add(
            _ResultCard(
              items: items,
              dropped: dropped,
              current: currentResult,
              location: widget.location,
              onReview: _review,
            ),
          );
      }
    }
    return Column(
      key: ValueKey(m.id),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (texts.isNotEmpty || inside.isNotEmpty) AiMessageBubble(text: texts.join('\n\n'), children: inside),
        ...cards,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final messages = [...?c?.messages, ?_pending];
    // Thẻ kết quả mới nhất là "Bản hiện tại", thẻ cũ hơn là "Bản trước" (app cũ: Current version).
    var lastMaterials = -1;
    for (final (i, m) in messages.indexed) {
      if (m.contents.any((x) => x is MaterialsContent)) lastMaterials = i;
    }
    final answering = _liveQuestions.where((q) => q.id == _otherFor).firstOrNull;
    final location = widget.location;
    final title = c?.title ?? (c == null ? 'Cuộc trò chuyện mới' : (c.firstUserText ?? 'Trợ lý vật liệu AI'));
    return AiChatScaffold(
      title: title,
      subtitle: title == 'Trợ lý vật liệu AI' ? null : 'Trợ lý vật liệu AI',
      actions: [
        IconButton(
          key: const Key('chat-history'),
          tooltip: 'Lịch sử trò chuyện',
          onPressed: _showHistory,
          icon: Icon(Icons.history_rounded, size: 22.sp, color: ColorName.gray55),
        ),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : messages.isEmpty
          ? _EmptyBody(onPick: (s) => _send(text: s))
          : ListView.builder(
              key: const Key('chat-list'),
              controller: _scroll,
              padding: EdgeInsets.fromLTRB(14.w, 10.h, 14.w, 12.h),
              itemCount: messages.length + (_typing ? 1 : 0),
              itemBuilder: (_, i) {
                // C5 [6] / C6 [6]: chỗ câu trả lời đang chờ: 3 chấm → bubble tạm (bước, suy nghĩ, chữ, khung xương).
                if (i == messages.length) {
                  return AiPendingSwitcher(
                    child: _turn.hasEvents
                        ? AiLiveTurn(key: const ValueKey('live-turn'), turn: _turn)
                        : const AiTypingIndicator(key: Key('typing'), label: 'AI đang trả lời…'),
                  );
                }
                final m = messages[i];
                final item = _message(m, latest: i == messages.length - 1, currentResult: i == lastMaterials);
                // Câu trả lời vừa về sau bubble tạm: hiện dần (fade 250 ms) đúng chỗ bubble tạm.
                return m.isUser
                    ? item
                    : _FadeIn(key: ValueKey('fade-${m.id}'), enabled: m.id == _arrivedId, child: item);
              },
            ),
      composer: (c?.finalized ?? false)
          ? _FinalizedBar(onNew: _newConversation)
          : AiComposer(
              controller: _input,
              focusNode: _focus,
              enabled: !_typing,
              hintText: 'Mô tả nhu cầu, tên vật liệu…',
              header: location == null || location.isEmpty ? null : _LocationLine(location),
              onAttach: _attach,
              answering: answering?.text,
              onCancelAnswer: () => setState(() {
                _otherFor = null;
                _input.clear();
              }),
              onSend: _submit,
            ),
    );
  }
}
