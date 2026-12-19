import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:image_picker/image_picker.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/photos/project_photos_repository.dart';
import '../../../core/result/result.dart';
import '../data/assistant_repository.dart';
import '../domain/assistant.dart';
import 'proposal_editor_screen.dart';
import 'widgets/inquiry_answer_form.dart';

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

/// C5 (thợ): chat AI gợi ý vật liệu, chép giao diện + luồng màn chat của app cũ (chatting_page):
/// đầu trang ‹ + tiêu đề, màn trống có gợi ý bắt đầu, tin thợ là bong bóng xanh bên phải, tin AI là chữ thường
/// (câu hỏi gạch đầu dòng), kết quả là 1 thẻ có nút "Xem danh sách" (app cũ: Review estimate), đang trả lời thì
/// hiện khung nhấp nháy, dưới cùng là dòng vị trí + ô nhập bo tròn 📎 / gửi.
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

  @override
  State<AssistantChatScreen> createState() => _AssistantChatScreenState();
}

class _AssistantChatScreenState extends State<AssistantChatScreen> {
  late final _repo = widget.repo ?? getIt<AssistantRepository>();
  late final _tasks = widget.tasks ?? getIt<BackgroundTasks>();
  final _input = TextEditingController();
  final _scroll = ScrollController();
  Conversation? _c;

  /// Các cuộc chat của dự án (mới nhất trước), cho nút lịch sử.
  List<Conversation> _history = const [];
  bool _typing = false;
  bool _loading = true;

  /// Tin của thợ đang gửi (hiện ngay, trước khi AI trả lời).
  ChatMessage? _pending;

  @override
  void initState() {
    super.initState();
    _input.addListener(() => setState(() {}));
    _init();
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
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
    });
    if (r case Err(:final error)) context.toast(error.message);
    _toBottom(jump: true);
  }

  void _newConversation() => setState(() {
    _c = null;
    _pending = null;
    _input.clear();
  });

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
    await _apply(() => _repo.send(id, text: t, photoId: photoId, event: event));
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

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final messages = [...?c?.messages, ?_pending];
    // Thẻ kết quả mới nhất là "Bản hiện tại", thẻ cũ hơn là "Bản trước" (app cũ: Current version).
    var lastMaterials = -1;
    for (final (i, m) in messages.indexed) {
      if (m.contents.any((x) => x is MaterialsContent)) lastMaterials = i;
    }
    return Scaffold(
      backgroundColor: Colors.white,
      resizeToAvoidBottomInset: true,
      appBar: AppPageHeader(
        title: c?.title ?? (c == null ? 'Cuộc trò chuyện mới' : (c.firstUserText ?? 'Trợ lý vật liệu AI')),
        actions: [
          AppCircleButton(
            key: const Key('chat-history'),
            icon: Icon(Icons.history_rounded, size: 18.sp, color: ColorName.gray55),
            padding: 9.w,
            onTap: _showHistory,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : messages.isEmpty
                  ? _EmptyBody(onPick: (s) => _send(text: s))
                  : ListView.builder(
                      key: const Key('chat-list'),
                      controller: _scroll,
                      padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 12.h),
                      itemCount: messages.length + (_typing ? 1 : 0),
                      itemBuilder: (_, i) => i == messages.length
                          ? const ChatShimmerTyping()
                          : _MessageBubble(
                              message: messages[i],
                              latest: i == messages.length - 1,
                              currentResult: i == lastMaterials,
                              busy: _typing,
                              finalized: c?.finalized ?? false,
                              location: widget.location,
                              onAnswer: (t) => _send(text: t),
                              onReview: _review,
                              onImage: (yes) => yes ? _apply(() => _repo.image(c!.id)) : _send(event: 'image_declined'),
                            ),
                    ),
            ),
            if (c?.finalized ?? false)
              _FinalizedBar(onNew: _newConversation)
            else
              ChatInputBar(
                controller: _input,
                busy: _typing,
                location: widget.location,
                hintText: 'Mô tả nhu cầu, tên vật liệu…',
                onSend: () => _send(text: _input.text),
                onAttach: _attach,
              ),
          ],
        ),
      ),
    );
  }
}
