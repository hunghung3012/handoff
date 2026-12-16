import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/photos/project_photos_repository.dart';
import '../../../core/result/result.dart';
import '../data/assistant_repository.dart';
import '../domain/assistant.dart';
import 'proposal_editor_screen.dart';

/// Gợi ý bắt đầu (giống thẻ "Getting started" của app cũ).
const _starters = [
  ('Gợi ý cả nhà', 'Gợi ý vật liệu hoàn thiện cho các khu vực đã đo của dự án này.'),
  ('Theo tên vật liệu', 'Tôi muốn dùng gạch 60x60 vân đá sáng, tìm sản phẩm phù hợp.'),
  ('Phòng ẩm, WC', 'Gợi ý vật liệu chống trơn, chịu ẩm cho WC và khu ướt.'),
  ('Tiết kiệm', 'Phân khúc tiết kiệm, ưu tiên vật liệu bền, dễ thi công.'),
];

/// C5 (thợ): chat với trợ lý AI để chọn vật liệu. AI hỏi thông tin → gợi ý danh sách → thợ xem / sửa → xác nhận →
/// hỏi tạo ảnh minh hoạ → áp vào dự toán / chốt gửi khách. Trả về danh sách khi bấm "Áp vào dự toán".
/// Giao diện theo màn chat của app cũ (bong bóng người dùng bên phải, tin trợ lý không viền, thẻ kết quả, gợi ý đầu).
class AssistantChatScreen extends StatefulWidget {
  const AssistantChatScreen({super.key, required this.projectId, this.conversationId, this.repo, this.tasks, this.pickImage});
  final String projectId;

  /// Mở lại hội thoại cũ; null = tạo mới khi gửi tin đầu.
  final String? conversationId;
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
  bool _typing = false;
  bool _loading = false;

  /// Tin của thợ đang gửi (hiện ngay, trước khi AI trả lời).
  ChatMessage? _pending;

  @override
  void initState() {
    super.initState();
    if (widget.conversationId != null) _open(widget.conversationId!);
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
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
    _toBottom();
  }

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
        }
      });

  /// Chạy 1 thao tác đổi hội thoại; thành công thì thay bản hiện có. Lỗi: báo + giữ nguyên.
  Future<void> _apply(Future<Result<Conversation>> Function() call, {bool typing = true}) async {
    setState(() => _typing = typing);
    _toBottom();
    final r = await call();
    if (!mounted) return;
    setState(() {
      _typing = false;
      _pending = null;
      if (r case Ok(:final value)) _c = value;
    });
    if (r case Err(:final error)) context.toast(error.message);
    _toBottom();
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
      (onProgress) => getIt<ProjectPhotosRepository>()
          .upload(widget.projectId, kind: 'survey', bytes: picked.$1, filename: picked.$2, onProgress: onProgress),
    );
    if (!mounted) return;
    if (up case Ok(:final value)) {
      final text = _input.text.trim();
      await _send(text: text.isEmpty ? 'Tìm vật liệu giống ảnh này' : text, photoId: value.id, photo: value);
    }
  }

  Future<void> _editProposal() async {
    final c = _c;
    if (c == null) return;
    final edited = await Navigator.of(context).push<List<ProposalLine>>(MaterialPageRoute(
      builder: (_) => ProposalEditorScreen(projectId: widget.projectId, lines: c.proposal, readOnly: c.finalized),
    ));
    if (edited == null || !mounted) return;
    await _apply(() => _repo.setProposal(c.id, edited), typing: false);
  }

  Future<void> _finalize() async {
    final c = _c;
    if (c == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Chốt gửi khách?'),
        content: const Text('Khách của dự án sẽ xem được danh sách vật liệu và ảnh minh hoạ. Sau khi chốt không chat tiếp '
            'trong hội thoại này (mở hội thoại mới nếu cần gợi ý lại).'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Chốt')),
        ],
      ),
    );
    if (ok != true) return;
    await _apply(() => _repo.finalize(c.id), typing: false);
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final messages = [...?c?.messages, ?_pending];
    final hasProposal = c != null && c.proposal.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text(c?.title ?? 'Trợ lý vật liệu AI'),
        actions: [
          if (hasProposal)
            IconButton(tooltip: 'Danh sách vật liệu', icon: const Icon(Icons.list_alt), onPressed: _editProposal),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          if (_loading) const LinearProgressIndicator(),
          Expanded(
            child: messages.isEmpty && !_loading
                ? _EmptyBody(onPick: (s) => _send(text: s))
                : ListView.builder(
                    key: const Key('chat-list'),
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    itemCount: messages.length + (_typing ? 1 : 0),
                    itemBuilder: (_, i) => i == messages.length
                        ? const _TypingIndicator()
                        : _MessageBubble(
                            message: messages[i],
                            latest: i == messages.length - 1,
                            busy: _typing,
                            finalized: c?.finalized ?? false,
                            onAnswer: (t) => _send(text: t),
                            onReview: _editProposal,
                            onConfirm: () => _send(event: 'proposal_confirmed'),
                            onImage: (yes) => yes
                                ? _apply(() => _repo.image(c!.id))
                                : _send(event: 'image_declined'),
                          ),
                  ),
          ),
          if (hasProposal) _ActionsBar(conversation: c, onApply: () => Navigator.of(context).pop(c.proposal), onFinalize: _finalize),
          if (!(c?.finalized ?? false))
            _InputBar(controller: _input, busy: _typing, onSend: () => _send(text: _input.text), onAttach: _attach),
        ]),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────
// Màn trống: gợi ý bắt đầu
// ─────────────────────────────────────────────────────────

class _EmptyBody extends StatelessWidget {
  const _EmptyBody({required this.onPick});
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(children: [
      Expanded(
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(color: scheme.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(18)),
              child: Icon(Icons.home_work_rounded, size: 34, color: scheme.primary),
            ),
            const SizedBox(height: 12),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 32),
              child: Text('Mô tả nhu cầu, nêu tên vật liệu hoặc gửi ảnh vật liệu mẫu. Trợ lý chỉ gợi ý sản phẩm có trong '
                  'catalog; giá lấy từ công bố giá, anh/chị duyệt trước khi dùng.', textAlign: TextAlign.center),
            ),
          ]),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 0, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Bắt đầu nhanh', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: Colors.grey.shade600)),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final (title, prompt) in _starters)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: _SuggestionChip(key: Key('starter-$title'), title: title, onTap: () => onPick(prompt)),
                ),
            ]),
          ),
        ]),
      ),
    ]);
  }
}

class _SuggestionChip extends StatelessWidget {
  const _SuggestionChip({super.key, required this.title, required this.onTap});
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 50,
          width: 120,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey.shade300),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 6, offset: const Offset(0, 2))],
          ),
          child: Center(
            child: Text(title, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
          ),
        ),
      );
}

// ─────────────────────────────────────────────────────────
// Tin nhắn
// ─────────────────────────────────────────────────────────

const _eventText = {
  'proposal_confirmed': 'Danh sách ổn',
  'image_declined': 'Không cần ảnh',
};

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    required this.latest,
    required this.busy,
    required this.finalized,
    required this.onAnswer,
    required this.onReview,
    required this.onConfirm,
    required this.onImage,
  });

  final ChatMessage message;

  /// Chỉ tin cuối cùng mới bấm được câu trả lời nhanh / nút hành động.
  final bool latest;
  final bool busy;
  final bool finalized;
  final ValueChanged<String> onAnswer;
  final VoidCallback onReview;
  final VoidCallback onConfirm;
  final ValueChanged<bool> onImage;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (message.isUser) {
      final text = message.text ?? _eventText[message.event] ?? '';
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          Flexible(
            child: Container(
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.72),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: scheme.primary,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(18), topRight: Radius.circular(18),
                  bottomLeft: Radius.circular(18), bottomRight: Radius.circular(4),
                ),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 6, offset: const Offset(0, 2))],
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                if (message.photo case final p?)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.network(p.thumbUrl, width: 160, height: 160, fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const SizedBox(width: 160, height: 60, child: Icon(Icons.image_outlined, color: Colors.white))),
                    ),
                  ),
                if (text.isNotEmpty) Text(text, style: TextStyle(color: scheme.onPrimary)),
              ]),
            ),
          ),
        ]),
      );
    }
    // Tin trợ lý: không viền, có biểu tượng (giống app cũ).
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const _BotAvatar(),
        const SizedBox(height: 8),
        for (final c in message.contents) Padding(padding: const EdgeInsets.only(bottom: 8), child: _content(context, c)),
      ]),
    );
  }

  Widget _content(BuildContext context, Content c) {
    final active = latest && !busy && !finalized;
    return switch (c) {
      TextContent(:final text) => Text(text),
      ObservationContent(:final text) => Text('Ảnh: $text', style: TextStyle(fontStyle: FontStyle.italic, color: Colors.grey.shade700)),
      InquiryContent(:final questions) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final q in questions) ...[
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 7, right: 8),
                child: Container(width: 6, height: 6, decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary, shape: BoxShape.circle)),
              ),
              Expanded(child: Text(q.text)),
            ]),
            Padding(
              padding: const EdgeInsets.only(left: 14, top: 4, bottom: 6),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final o in q.options)
                  ActionChip(key: Key('answer-${q.id}-$o'), label: Text(o), onPressed: active ? () => onAnswer(o) : null),
              ]),
            ),
          ],
        ]),
      MaterialsContent(:final items, :final dropped) =>
        _MaterialsCard(items: items, dropped: dropped, active: active, onReview: onReview, onConfirm: onConfirm),
      ImageOfferContent(:final options) => Wrap(spacing: 8, children: [
          FilledButton.icon(
            key: const Key('image-yes'),
            onPressed: active ? () => onImage(true) : null,
            icon: const Icon(Icons.image_outlined),
            label: Text(options.first),
          ),
          OutlinedButton(key: const Key('image-no'), onPressed: active ? () => onImage(false) : null, child: Text(options.last)),
        ]),
      ImageContent(:final image, :final caption, :final placeholder) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (image != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(image.url ?? image.thumbUrl, key: const Key('generated-image'), fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const SizedBox(height: 120, child: Center(child: Icon(Icons.broken_image_outlined)))),
            ),
          const SizedBox(height: 4),
          Text(caption + (placeholder ? ' · ảnh tạm' : ''), style: Theme.of(context).textTheme.bodySmall),
        ]),
    };
  }
}

/// Thẻ kết quả (giống thẻ dự toán của app cũ): tóm tắt danh sách + "Xem & sửa" + "Danh sách ổn".
class _MaterialsCard extends StatelessWidget {
  const _MaterialsCard({required this.items, required this.dropped, required this.active, required this.onReview, required this.onConfirm});
  final List<ProposalLine> items;
  final List<String> dropped;
  final bool active;
  final VoidCallback onReview;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.07), blurRadius: 8, offset: const Offset(0, 2))],
      ),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: Text('Vật liệu đề xuất', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: scheme.primary.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(20)),
            child: Text('${items.length} dòng', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: scheme.primary)),
          ),
        ]),
        const SizedBox(height: 8),
        for (final l in items.take(6))
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text.rich(TextSpan(children: [
              TextSpan(text: '${l.room ?? ''} · ${surfaceVi[l.surface]}: ', style: const TextStyle(fontWeight: FontWeight.w500)),
              TextSpan(text: l.material?.name ?? l.resourceId),
              if (l.material?.unitPrice case final p?) TextSpan(text: ' — ${vnd(p)}/${l.material!.unit}', style: TextStyle(color: Colors.grey.shade700)),
            ])),
          ),
        if (items.length > 6) Text('… và ${items.length - 6} dòng khác', style: Theme.of(context).textTheme.bodySmall),
        if (dropped.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Đã bỏ ${dropped.length} gợi ý không hợp lệ (không có trong catalog / sai hạng mục).',
                style: TextStyle(fontSize: 12, color: Colors.orange.shade800)),
          ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 6, children: [
          FilledButton(key: const Key('proposal-review'), onPressed: onReview, child: const Text('Xem & sửa danh sách')),
          if (active)
            OutlinedButton(key: const Key('proposal-confirm'), onPressed: onConfirm, child: const Text('Danh sách ổn')),
        ]),
      ]),
    );
  }
}

class _BotAvatar extends StatelessWidget {
  const _BotAvatar();

  @override
  Widget build(BuildContext context) {
    final p = Theme.of(context).colorScheme.primary;
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(color: p.withValues(alpha: 0.12), shape: BoxShape.circle),
      child: Icon(Icons.home_work_rounded, size: 16, color: p),
    );
  }
}

/// Đang trả lời: biểu tượng + các dòng nhấp nháy (thay cho shimmer của app cũ, không thêm thư viện).
class _TypingIndicator extends StatefulWidget {
  const _TypingIndicator();
  @override
  State<_TypingIndicator> createState() => _TypingIndicatorState();
}

class _TypingIndicatorState extends State<_TypingIndicator> with SingleTickerProviderStateMixin {
  late final _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    Widget line(double width) => Container(
          width: width, height: 12, margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(6)),
        );
    return Padding(
      key: const Key('typing'),
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const _BotAvatar(),
        const SizedBox(height: 10),
        FadeTransition(
          opacity: Tween(begin: 0.35, end: 1.0).animate(_a),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [line(w * 0.6), line(w * 0.45), line(w * 0.3)]),
        ),
        Text('Trợ lý đang tra catalog, có thể mất vài chục giây…', style: Theme.of(context).textTheme.bodySmall),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────
// Thanh hành động + ô nhập
// ─────────────────────────────────────────────────────────

class _ActionsBar extends StatelessWidget {
  const _ActionsBar({required this.conversation, required this.onApply, required this.onFinalize});
  final Conversation conversation;
  final VoidCallback onApply;
  final VoidCallback onFinalize;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: Colors.grey.shade200))),
        child: Row(children: [
          Expanded(
            child: FilledButton.icon(
              key: const Key('apply-estimate'),
              onPressed: onApply,
              icon: const Icon(Icons.playlist_add_check),
              label: Text('Áp vào dự toán (${conversation.proposal.length})'),
            ),
          ),
          const SizedBox(width: 8),
          if (conversation.finalized)
            const Chip(avatar: Icon(Icons.check, size: 16), label: Text('Đã gửi khách'))
          else
            OutlinedButton(key: const Key('finalize'), onPressed: onFinalize, child: const Text('Chốt gửi khách')),
        ]),
      );
}

class _InputBar extends StatelessWidget {
  const _InputBar({required this.controller, required this.busy, required this.onSend, required this.onAttach});
  final TextEditingController controller;
  final bool busy;
  final VoidCallback onSend;
  final VoidCallback onAttach;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(border: Border(top: BorderSide(color: Colors.grey.shade200))),
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.grey.shade100,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: Colors.grey.shade200),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(children: [
          IconButton(
            key: const Key('attach'),
            tooltip: 'Gửi ảnh vật liệu',
            onPressed: busy ? null : onAttach,
            icon: const Icon(Icons.add_photo_alternate_outlined),
          ),
          Expanded(
            child: TextField(
              key: const Key('chat-input'),
              controller: controller,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => busy ? null : onSend(),
              decoration: const InputDecoration(
                hintText: 'Mô tả nhu cầu, tên vật liệu…',
                border: InputBorder.none,
                isDense: true,
                filled: false,
                contentPadding: EdgeInsets.symmetric(vertical: 10, horizontal: 4),
              ),
            ),
          ),
          ListenableBuilder(
            listenable: controller,
            builder: (_, _) => IconButton.filled(
              key: const Key('send'),
              onPressed: busy || controller.text.trim().isEmpty ? null : onSend,
              style: IconButton.styleFrom(backgroundColor: scheme.primary),
              icon: Icon(Icons.arrow_upward_rounded, color: scheme.onPrimary, size: 18),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Mở chat AI của dự án; trả về danh sách vật liệu khi thợ bấm "Áp vào dự toán".
Future<List<ProposalLine>?> openAssistantChat(BuildContext context, String projectId) =>
    Navigator.of(context).push<List<ProposalLine>>(MaterialPageRoute(builder: (_) => AssistantChatScreen(projectId: projectId)));
