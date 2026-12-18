import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../../core/result/result.dart';
import '../../data/catalog_repository.dart';
import '../../domain/material.dart';
import '../../domain/material_import.dart';
import 'import_preview_screen.dart';
import 'import_source_screen.dart';

/// Nhập vật liệu qua AI: tải file → AI đọc bảng, ghép cột, hỏi chỗ thiếu → người dùng trả lời / yêu cầu sửa
/// (điền giá, đổi nhóm, bỏ dòng…) → AI báo sẵn sàng → "Xem bảng & nhập". Pop(true) khi đã nhập.
class AiImportScreen extends StatefulWidget {
  const AiImportScreen({super.key, required this.repo, required this.categories, required this.file});
  final CatalogRepository repo;
  final List<MaterialCategory> categories;
  final (Uint8List, String) file;

  @override
  State<AiImportScreen> createState() => _AiImportScreenState();
}

class _AiImportScreenState extends State<AiImportScreen> {
  ImportSession? _s;
  String? _error;
  bool _thinking = true;
  String? _pending;
  final _input = TextEditingController();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _thinking = true;
      _error = null;
    });
    final r = await widget.repo.startImport('ai', widget.file.$1, widget.file.$2);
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
    });
    _toBottom();
    final r = await widget.repo.sendImportMessage(s.id, text.trim());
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
            for (final m in msgs) _Bubble(message: m),
            if (_pending != null) _Bubble(message: ImportMessage(fromUser: true, text: _pending!, at: DateTime.now())),
            if (_thinking) const _Typing(),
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
        if (lastQuestions.isNotEmpty) _QuickReplies(questions: lastQuestions, onPick: _send),
        _Composer(controller: _input, enabled: s != null && !_thinking && !s.committed, onSend: _send),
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

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message});
  final ImportMessage message;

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
        for (final q in message.questions)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.help_outline, size: 16, color: scheme.primary),
              const SizedBox(width: 6),
              Expanded(child: Text(q.text, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5))),
            ]),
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

class _QuickReplies extends StatelessWidget {
  const _QuickReplies({required this.questions, required this.onPick});
  final List<ImportQuestion> questions;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Wrap(spacing: 8, runSpacing: 6, children: [
          for (final q in questions)
            for (final o in q.options)
              ActionChip(
                avatar: const Icon(Icons.reply, size: 16),
                label: Text(o),
                tooltip: q.text,
                // Gửi kèm câu hỏi để AI biết đang trả lời câu nào.
                onPressed: () => onPick(questions.length > 1 ? '${q.text} → $o' : o),
              ),
        ]),
      );
}

class _Composer extends StatelessWidget {
  const _Composer({required this.controller, required this.enabled, required this.onSend});
  final TextEditingController controller;
  final bool enabled;
  final ValueChanged<String> onSend;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        child: Row(children: [
          Expanded(
            child: TextField(
              key: const Key('ai-input'),
              controller: controller,
              enabled: enabled,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              onSubmitted: onSend,
              decoration: InputDecoration(
                hintText: 'VD: dòng gạch chống trơn giá 150k · bỏ các dòng sơn · lấy giá Sở XD cho dòng thiếu giá',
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
            onPressed: enabled ? () => onSend(controller.text) : null,
            icon: const Icon(Icons.send_rounded),
          ),
        ]),
      ),
    );
  }
}
