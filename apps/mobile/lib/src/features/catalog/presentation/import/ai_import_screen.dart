import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../../common/common.dart';
import '../../../../core/result/result.dart';
import '../../../assistant/presentation/assistant_turn_controller.dart';
import '../../../direct_chat/data/chat_socket.dart';
import '../../data/catalog_repository.dart';
import '../../domain/material.dart';
import '../../domain/material_import.dart';
import 'import_preview_screen.dart';
import 'import_source_screen.dart';

/// Nhập vật liệu qua AI: tải file → AI đọc bảng, ghép cột, hỏi chỗ thiếu → người dùng trả lời / yêu cầu sửa
/// (điền giá, đổi nhóm, bỏ dòng…) → AI báo sẵn sàng → "Xem bảng & nhập". Pop(true) khi đã nhập.
class AiImportScreen extends StatefulWidget {
  const AiImportScreen({super.key, required this.repo, required this.categories, required this.file, this.realtime});
  final CatalogRepository repo;
  final List<MaterialCategory> categories;
  final (Uint8List, String) file;

  /// C5 [8]: kênh realtime nhận tiến trình lượt AI (null = chỉ 3 chấm như cũ).
  final ChatRealtime? realtime;

  @override
  State<AiImportScreen> createState() => _AiImportScreenState();
}

class _AiImportScreenState extends State<AiImportScreen> {
  ImportSession? _s;
  String? _error;
  bool _thinking = true;
  String? _pending;

  /// C6 [5]: trả lời tạm cho câu hỏi của tin AI mới nhất (chỉ số câu → trả lời). Gửi 1 lần bằng "Gửi trả lời".
  final Map<int, String> _answers = {};

  /// Câu đang trả lời bằng "Khác…" (gõ ở ô nhập bên dưới); null = ô nhập gõ tự do.
  int? _otherFor;
  final _focus = FocusNode();
  final _input = TextEditingController();
  final _scroll = ScrollController();

  /// C5 [8]: lượt AI đang chạy (bước, suy nghĩ, chữ, khung xương bảng) từ WebSocket.
  late final AssistantTurnController? _turn = switch (widget.realtime) {
    final rt? => AssistantTurnController(rt, idKey: 'importId'),
    null => null,
  };

  @override
  void initState() {
    super.initState();
    _turn
      ?..attach()
      ..addListener(_onTurn);
    _start();
  }

  void _onTurn() {
    if (!mounted) return;
    setState(() {});
    _toBottom();
  }

  @override
  void dispose() {
    _turn
      ?..removeListener(_onTurn)
      ..dispose();
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _thinking = true;
      _error = null;
    });
    _turn?.begin(null); // id phiên nhập có sau khi POST trả về
    final r = await widget.repo.startImport('ai', widget.file.$1, widget.file.$2);
    _turn?.end();
    if (!mounted) return;
    setState(() {
      _thinking = false;
      switch (r) {
        case Ok(:final value):
          _s = value;
        case Err(:final error):
          _error = error.message;
      }
    });
    _toBottom();
  }

  Future<void> _send(String text) async {
    final s = _s;
    if (s == null || text.trim().isEmpty || _thinking) return;
    _input.clear();
    setState(() {
      _thinking = true;
      _pending = text.trim();
      _error = null;
      _answers.clear();
      _otherFor = null;
    });
    _toBottom();
    _turn?.begin(s.id);
    final r = await widget.repo.sendImportMessage(s.id, text.trim());
    _turn?.end();
    if (!mounted) return;
    setState(() {
      _thinking = false;
      _pending = null;
      switch (r) {
        case Ok(:final value):
          _s = value;
        case Err(:final error):
          _error = error.message;
          _input.text = text;
      }
    });
    _toBottom();
  }

  /// C6 [5]: chọn / bỏ chọn 1 lựa chọn của câu [i].
  void _choose(int i, String option) => setState(() {
        if (_answers[i] == option) {
          _answers.remove(i);
        } else {
          _answers[i] = option;
        }
        if (_otherFor == i) _otherFor = null;
      });

  /// C6 [5]: "Khác…" → gõ trả lời cho câu [i] ở ô nhập bên dưới.
  void _other(int i) {
    setState(() => _otherFor = i);
    _input.text = _answers[i] ?? '';
    _focus.requestFocus();
  }

  /// C6 [5]: ô nhập đang "Khác…" thì ghi trả lời cho câu đó (không gửi); còn lại gửi tin tự do.
  void _submitInput(List<ImportQuestion> questions, String text) {
    final i = _otherFor;
    if (i == null || i >= questions.length) {
      _send(text);
      return;
    }
    final t = text.trim();
    setState(() {
      if (t.isEmpty) {
        _answers.remove(i);
      } else {
        _answers[i] = t;
      }
      _otherFor = null;
    });
    _input.clear();
  }

  /// C6 [5]: gửi 1 tin, mỗi câu đã trả lời 1 dòng "câu hỏi → trả lời" để AI biết trả lời nào thuộc câu nào.
  void _sendAnswers(List<ImportQuestion> questions) {
    final lines = [
      for (final (i, q) in questions.indexed)
        if (_answers[i] case final a?) '${q.text} → $a',
    ];
    if (lines.isNotEmpty) _send(lines.join('\n'));
  }

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      });

  Future<void> _preview() async {
    final s = _s;
    if (s == null) return;
    final done = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => ImportPreviewScreen(repo: widget.repo, session: s, categories: widget.categories),
    ));
    if (done == true && mounted) Navigator.pop(context, true);
  }

  /// C6 [4]: mở màn xem bảng thô của file gốc.
  void _openSource() {
    final s = _s;
    if (s == null || !s.hasSource) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ImportSourceScreen(repo: widget.repo, sessionId: s.id, filename: s.filename),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = _s;
    final msgs = s?.messages ?? const <ImportMessage>[];
    final lastQuestions = msgs.isNotEmpty && !msgs.last.fromUser && !_thinking ? msgs.last.questions : const <ImportQuestion>[];
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(children: [
          const CircleAvatar(radius: 17, backgroundColor: Color(0xFF6D28D9), child: Icon(Icons.auto_awesome, size: 18, color: Colors.white)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Nhập vật liệu qua AI', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600)),
              Text(widget.file.$2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: scheme.outline)),
            ]),
          ),
        ]),
      ),
      body: Column(children: [
        if (s != null) _TableStrip(session: s, onOpen: _preview, onOpenSource: _openSource),
        Expanded(
          child: ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(12, 12, 12, 12), children: [
            _SystemNote(text: 'Bạn tải lên "${widget.file.$2}". AI chỉ ghép cột và điền theo lời bạn; giá phải lấy từ file, '
                'từ con số bạn nói, hoặc giá tham khảo Sở XD. Mọi thứ hiện ở bảng để bạn soát trước khi nhập.'),
            for (final (i, m) in msgs.indexed)
              _Bubble(
                message: m,
                // Chỉ tin AI mới nhất (chưa trả lời) mới chọn được đáp án ngay dưới câu hỏi.
                answers: i == msgs.length - 1 && lastQuestions.isNotEmpty
                    ? _QuestionAnswers(answers: _answers, otherFor: _otherFor, onChoose: _choose, onOther: _other, onSend: () => _sendAnswers(lastQuestions))
                    : null,
              ),
            if (_pending != null) _Bubble(message: ImportMessage(fromUser: true, text: _pending!, at: DateTime.now())),
            if (_thinking)
              AiPendingSwitcher(
                child: _turn?.hasEvents ?? false
                    ? _LiveImportTurn(key: const ValueKey('live-import'), turn: _turn!)
                    : const _Typing(),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Material(
                  color: scheme.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                  child: ListTile(
                    leading: Icon(Icons.error_outline, color: scheme.onErrorContainer),
                    title: Text(_error!, style: TextStyle(color: scheme.onErrorContainer)),
                    trailing: s == null ? TextButton(onPressed: _start, child: const Text('Thử lại')) : null,
                  ),
                ),
              ),
            if (s != null && s.ready && !_thinking) _ReadyCard(session: s, onOpen: _preview),
          ]),
        ),
        _Composer(
          controller: _input,
          focusNode: _focus,
          enabled: s != null && !_thinking && !s.committed,
          answering: _otherFor != null && _otherFor! < lastQuestions.length ? lastQuestions[_otherFor!].text : null,
          onCancelAnswer: () => setState(() {
            _otherFor = null;
            _input.clear();
          }),
          onSend: (t) => _submitInput(lastQuestions, t),
        ),
      ]),
    );
  }
}

/// Dải trên cùng: tình trạng bảng (bao nhiêu dòng nhập được), bấm xem bảng hoặc xem file gốc.
class _TableStrip extends StatelessWidget {
  const _TableStrip({required this.session, required this.onOpen, required this.onOpenSource});
  final ImportSession session;
  final VoidCallback onOpen;
  final VoidCallback onOpenSource;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = session;
    final frac = s.total == 0 ? 0.0 : s.okCount / s.total;
    return Material(
      color: scheme.surfaceContainerLow,
      child: InkWell(
        onTap: s.total == 0 ? (s.hasSource ? onOpenSource : null) : onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
          child: Row(children: [
            Icon(Icons.table_chart_outlined, color: scheme.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.total == 0 ? 'Chưa dựng được bảng' : '${s.okCount}/${s.total} dòng nhập được', style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: frac,
                    minHeight: 6,
                    backgroundColor: scheme.surfaceContainerHighest,
                    color: frac == 1 ? const Color(0xFF16A34A) : const Color(0xFFF59E0B),
                  ),
                ),
              ]),
            ),
            const SizedBox(width: 8),
            if (s.total == 0)
              TextButton(
                key: const Key('ai-open-source'),
                onPressed: s.hasSource ? onOpenSource : null,
                child: const Text('Xem file gốc'),
              )
            else ...[
              if (s.hasSource)
                IconButton(
                  key: const Key('ai-open-source'),
                  tooltip: 'File gốc',
                  onPressed: onOpenSource,
                  icon: const Icon(Icons.description_outlined),
                ),
              TextButton(onPressed: onOpen, child: const Text('Xem bảng')),
            ],
          ]),
        ),
      ),
    );
  }
}

class _SystemNote extends StatelessWidget {
  const _SystemNote({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(10)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.shield_outlined, size: 16, color: Theme.of(context).colorScheme.outline),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: TextStyle(fontSize: 12.5, color: Theme.of(context).colorScheme.outline))),
          ]),
        ),
      );
}

/// C6 [5]: trạng thái trả lời các câu hỏi của tin AI mới nhất (màn giữ, bong bóng chỉ hiện).
class _QuestionAnswers {
  const _QuestionAnswers({required this.answers, required this.otherFor, required this.onChoose, required this.onOther, required this.onSend});
  final Map<int, String> answers;
  final int? otherFor;
  final void Function(int index, String option) onChoose;
  final ValueChanged<int> onOther;
  final VoidCallback onSend;
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, this.answers});
  final ImportMessage message;
  final _QuestionAnswers? answers;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final me = message.fromUser;
    final time = '${message.at.hour.toString().padLeft(2, '0')}:${message.at.minute.toString().padLeft(2, '0')}';
    final bubble = Container(
      constraints: const BoxConstraints(maxWidth: 560),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: me ? scheme.primary : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(16),
          topRight: const Radius.circular(16),
          bottomLeft: Radius.circular(me ? 16 : 4),
          bottomRight: Radius.circular(me ? 4 : 16),
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SelectableText(message.text, style: TextStyle(color: me ? scheme.onPrimary : scheme.onSurface, height: 1.4, fontSize: 14.5)),
        for (final (i, q) in message.questions.indexed) ...[
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              answers?.answers[i] != null
                  ? const Icon(Icons.check_circle, size: 16, color: Color(0xFF16A34A))
                  : Icon(Icons.help_outline, size: 16, color: scheme.primary),
              const SizedBox(width: 6),
              Expanded(child: Text(q.text, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5))),
            ]),
          ),
          if (answers case final a?) _Choices(index: i, question: q, state: a),
        ],
        if (answers case final a? when message.questions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: FilledButton.icon(
              key: const Key('ai-send-answers'),
              onPressed: a.answers.isEmpty ? null : a.onSend,
              icon: const Icon(Icons.send_rounded, size: 16),
              label: Text('Gửi trả lời (đã trả lời ${a.answers.length}/${message.questions.length})'),
            ),
          ),
        if (message.dropped.isNotEmpty)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              dense: true,
              leading: const Icon(Icons.filter_alt_off_outlined, size: 16, color: Color(0xFFB45309)),
              title: Text('Hệ thống đã bỏ ${message.dropped.length} gợi ý không hợp lệ của AI',
                  style: const TextStyle(fontSize: 12.5, color: Color(0xFFB45309))),
              children: [for (final d in message.dropped) Align(alignment: Alignment.centerLeft, child: Text('• $d', style: const TextStyle(fontSize: 12)))],
            ),
          ),
      ]),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: me ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!me) ...[
            const CircleAvatar(radius: 14, backgroundColor: Color(0xFFEDE9FE), child: Icon(Icons.auto_awesome, size: 15, color: Color(0xFF6D28D9))),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Column(crossAxisAlignment: me ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
              bubble,
              Padding(padding: const EdgeInsets.only(top: 2, left: 4, right: 4), child: Text(time, style: TextStyle(fontSize: 11, color: scheme.outline))),
            ]),
          ),
        ],
      ),
    );
  }
}

/// C5 [8]: lượt AI đang chạy: bước → suy nghĩ → lời nhắn chạy dần → khung xương bảng nhập (bảng không chạy dần).
class _LiveImportTurn extends StatelessWidget {
  const _LiveImportTurn({super.key, required this.turn});
  final AssistantTurnController turn;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (turn.steps.isNotEmpty) AiProgressSteps(steps: turn.steps),
        if (turn.thinking.isNotEmpty) ...[
          const SizedBox(height: 6),
          AiThinkingPanel(text: turn.thinking, seconds: turn.thinkingSeconds),
        ],
        if (turn.text.isNotEmpty) ...[
          const SizedBox(height: 8),
          AiStreamingText(text: turn.text, streaming: !turn.done),
        ],
        if (turn.pending.contains('import_table')) ...[
          const SizedBox(height: 8),
          // Cột như bảng xem trước: dòng · tên (+ quy cách) · nhóm · đơn giá.
          const AiSkeletonTable(text: 'Đang dựng bảng vật liệu…', rows: 4, columns: [0.10, 0.42, 0.20, 0.16]),
        ],
      ],
    ),
  );
}

class _Typing extends StatefulWidget {
  const _Typing();
  @override
  State<_Typing> createState() => _TypingState();
}

class _TypingState extends State<_Typing> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        const CircleAvatar(radius: 14, backgroundColor: Color(0xFFEDE9FE), child: Icon(Icons.auto_awesome, size: 15, color: Color(0xFF6D28D9))),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(16)),
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, _) => Row(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < 3; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Opacity(
                    opacity: 0.3 + 0.7 * (((_c.value * 3 - i) % 3) < 1 ? 1 : 0),
                    child: CircleAvatar(radius: 3.5, backgroundColor: scheme.outline),
                  ),
                ),
              const SizedBox(width: 8),
              Text('AI đang đọc bảng…', style: TextStyle(fontSize: 12.5, color: scheme.outline)),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _ReadyCard extends StatelessWidget {
  const _ReadyCard({required this.session, required this.onOpen});
  final ImportSession session;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFFDCFCE7), Color(0xFFECFDF5)]),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF86EFAC)),
          ),
          child: Row(children: [
            const Icon(Icons.task_alt, color: Color(0xFF15803D), size: 30),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Bảng đã sẵn sàng', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                Text('${session.okCount}/${session.total} dòng nhập được. Xem lại bảng rồi bấm Nhập.', style: const TextStyle(fontSize: 13)),
              ]),
            ),
            FilledButton.icon(
              key: const Key('ai-open-table'),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF15803D)),
              onPressed: onOpen,
              icon: const Icon(Icons.table_view, size: 18),
              label: const Text('Xem bảng & nhập'),
            ),
          ]),
        ),
      );
}

/// C6 [5]: lựa chọn ngay dưới 1 câu hỏi (chọn 1, bấm lại = bỏ) + "Khác…" để gõ ở ô nhập bên dưới.
class _Choices extends StatelessWidget {
  const _Choices({required this.index, required this.question, required this.state});
  final int index;
  final ImportQuestion question;
  final _QuestionAnswers state;

  @override
  Widget build(BuildContext context) {
    final picked = state.answers[index];
    final custom = picked != null && !question.options.contains(picked);
    return Padding(
      padding: const EdgeInsets.only(top: 6, left: 22),
      child: Wrap(spacing: 6, runSpacing: 6, children: [
        for (final (k, o) in question.options.indexed)
          ChoiceChip(
            key: Key('ai-choice-$index-$k'),
            label: Text(o),
            selected: picked == o,
            visualDensity: VisualDensity.compact,
            onSelected: (_) => state.onChoose(index, o),
          ),
        ChoiceChip(
          key: Key('ai-other-$index'),
          avatar: const Icon(Icons.edit_outlined, size: 16),
          label: Text(custom ? (picked.length > 40 ? '${picked.substring(0, 40)}…' : picked) : 'Khác…'),
          selected: custom || state.otherFor == index,
          visualDensity: VisualDensity.compact,
          onSelected: (_) => state.onOther(index),
        ),
      ]),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.onSend,
    required this.onCancelAnswer,
    this.answering,
  });
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final ValueChanged<String> onSend;
  final VoidCallback onCancelAnswer;

  /// C6 [5]: đang gõ câu trả lời "Khác…" cho câu hỏi này (null = gõ tự do).
  final String? answering;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (answering != null)
            Container(
              key: const Key('ai-answering'),
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.only(left: 12),
              decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(10)),
              child: Row(children: [
                Icon(Icons.subdirectory_arrow_right, size: 16, color: scheme.onPrimaryContainer),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('Trả lời: $answering', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: scheme.onPrimaryContainer)),
                ),
                IconButton(
                  key: const Key('ai-answering-cancel'),
                  tooltip: 'Huỷ',
                  visualDensity: VisualDensity.compact,
                  onPressed: onCancelAnswer,
                  icon: const Icon(Icons.close, size: 18),
                ),
              ]),
            ),
          Row(children: [
          Expanded(
            child: TextField(
              key: const Key('ai-input'),
              controller: controller,
              focusNode: focusNode,
              enabled: enabled,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              onSubmitted: onSend,
              decoration: InputDecoration(
                hintText: answering != null ? 'Gõ câu trả lời rồi bấm ✓' : 'VD: dòng gạch chống trơn giá 150k · bỏ các dòng sơn · lấy giá Sở XD cho dòng thiếu giá',
                hintMaxLines: 2,
                filled: true,
                fillColor: scheme.surfaceContainerHigh,
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            key: const Key('ai-send'),
            tooltip: answering != null ? 'Xong' : 'Gửi',
            onPressed: enabled ? () => onSend(controller.text) : null,
            icon: Icon(answering != null ? Icons.check_rounded : Icons.send_rounded),
          ),
          ]),
        ]),
      ),
    );
  }
}
