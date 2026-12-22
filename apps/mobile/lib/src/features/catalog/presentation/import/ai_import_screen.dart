import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../common/common.dart';
import '../../../../core/result/result.dart';
import '../../../direct_chat/data/chat_socket.dart';
import '../../data/catalog_repository.dart';
import '../../domain/material.dart';
import '../../domain/material_import.dart';
import 'ai_import_controller.dart';
import 'import_documents_screen.dart';
import 'import_preview_screen.dart';
import 'import_sessions_sheet.dart';
import 'import_upload_panel.dart';

/// C6 [5]: nhập vật liệu qua AI trên bộ khung chat chung. Vào thẳng khung chat (phiên rỗng đã tạo), panel
/// "Tải tài liệu" mở sẵn (đóng được, 📎 mở lại), chưa có file vẫn hỏi về vật liệu được. Tải nhiều file; nút
/// "Tài liệu (n)" có ngay khi có file. Câu hỏi trỏ tới 1 dòng thì gạch chân, bấm mở đúng file + dòng.
/// Pop(true) khi đã nhập.
class AiImportScreen extends StatefulWidget {
  const AiImportScreen({
    super.key,
    required this.repo,
    required this.categories,
    required this.session,
    required this.realtime,
    this.pickFiles = pickImportFiles,
    this.takePhoto = _takePhoto,
  });

  final CatalogRepository repo;
  final List<MaterialCategory> categories;

  /// Phiên đã tạo (rỗng hoặc đang dở).
  final ImportSession session;
  final ChatRealtime realtime;

  /// Test truyền hàm giả.
  final PickImportFiles pickFiles;

  /// C6 [5b]: chụp ảnh bảng giá giấy (mặc định camera của image_picker; web mở chọn ảnh).
  final Future<UploadFile?> Function() takePhoto;

  static Future<UploadFile?> _takePhoto() async {
    final f = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 2400, imageQuality: 85);
    return f == null ? null : UploadFile(f.name.isEmpty ? 'anh-chup.jpg' : f.name, await f.readAsBytes());
  }

  @override
  State<AiImportScreen> createState() => _AiImportScreenState();
}

class _AiImportScreenState extends State<AiImportScreen> {
  late final _c = AiImportController(widget.repo, widget.session, widget.realtime);
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();

  /// Panel tải hiện ngay từ đầu.
  bool _panel = true;

  /// Trả lời các câu hỏi của tin AI mới nhất (chỉ số câu → lựa chọn). Gửi 1 lần bằng "Gửi trả lời".
  final Map<int, Set<String>> _answers = {};

  /// Câu đang trả lời bằng "Khác…" (gõ ở ô dưới); null = ô nhập gõ tự do.
  int? _otherFor;
  late int _seen = widget.session.messages.length;

  /// C6 [7]: phiên dở gần nhất (thẻ "Tiếp tục" khi đang ở phiên mới).
  ImportSessionSummary? _resume;

  @override
  void initState() {
    super.initState();
    _loadResume();
    _c.addListener(_onChange);
    _c.turn.addListener(_onTurn);
    _input.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _c.turn.removeListener(_onTurn);
    _c
      ..removeListener(_onChange)
      ..dispose();
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// C6 [7]: chỉ ở phiên mới (chưa tin, chưa file) mới gợi ý mở lại phiên dở.
  Future<void> _loadResume() async {
    final s = widget.session;
    if (s.messages.isNotEmpty || s.hasSource || s.committed) return;
    final r = await widget.repo.aiImports(status: 'open');
    if (!mounted) return;
    if (r case Ok(:final value)) {
      setState(() => _resume = value.where((x) => x.id != s.id).firstOrNull);
    }
  }

  /// C6 [7]: mở phiên khác (đang dở hoặc đã nhập) chồng lên màn này; phiên đó nhập xong thì đóng luôn màn này.
  Future<void> _openSession(String id) async {
    final r = await widget.repo.importSession(id);
    if (!mounted) return;
    switch (r) {
      case Err(:final error):
        context.toast(error.message);
      case Ok(:final value):
        final done = await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => AiImportScreen(
              repo: widget.repo,
              categories: widget.categories,
              session: value,
              realtime: widget.realtime,
              pickFiles: widget.pickFiles,
              takePhoto: widget.takePhoto,
            ),
          ),
        );
        if (done == true && mounted) Navigator.pop(context, true);
    }
  }

  Future<void> _history() async {
    final picked = await ImportSessionsSheet.show(context, widget.repo, currentId: _c.id);
    if (picked != null && mounted) await _openSession(picked.id);
  }

  void _onChange() {
    if (!mounted) return;
    final n = _c.session.messages.length;
    final fresh = n != _seen;
    setState(() {
      if (fresh) {
        _seen = n;
        _answers.clear();
        _otherFor = null;
      }
    });
    if (fresh || _c.busy) _toBottom();
  }

  /// Bubble tạm của lượt AI cao dần: chỉ cuộn theo khi người dùng đang ở gần cuối.
  void _onTurn() {
    if (!_scroll.hasClients || _scroll.position.pixels >= _scroll.position.maxScrollExtent - 80) _toBottom();
  }

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_scroll.hasClients) {
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  });

  Future<void> _pick() async {
    final files = await widget.pickFiles();
    if (files.isEmpty || !mounted) return;
    await _c.upload(files);
  }

  Future<void> _camera() async {
    final f = await widget.takePhoto();
    if (f == null || !mounted) return;
    await _c.upload([f]);
  }

  List<ImportQuestion> get _lastQuestions {
    final msgs = _c.session.messages;
    return msgs.isNotEmpty && !msgs.last.fromUser && !_c.busy ? msgs.last.questions : const [];
  }

  /// Ô nhập: đang "Khác…" thì ghi trả lời cho câu đó (không gửi); còn lại gửi tin tự do.
  Future<void> _submit(String text) async {
    final t = text.trim();
    final i = _otherFor;
    final qs = _lastQuestions;
    if (i != null && i < qs.length) {
      setState(() {
        // Câu chọn nhiều giữ các lựa chọn có sẵn, thay câu tự nhập cũ; câu chọn 1 chỉ còn câu tự nhập.
        final keep = qs[i].multi ? (_answers[i] ?? const <String>{}).where(qs[i].options.contains).toSet() : <String>{};
        if (t.isNotEmpty) keep.add(t);
        if (keep.isEmpty) {
          _answers.remove(i);
        } else {
          _answers[i] = keep;
        }
        _otherFor = null;
      });
      _input.clear();
      return;
    }
    if (t.isEmpty) return;
    _input.clear();
    _toBottom();
    final ok = await _c.send(t);
    if (!ok && mounted) _input.text = t;
  }

  /// Gửi 1 tin, mỗi câu đã trả lời 1 dòng "câu hỏi → trả lời".
  void _sendAnswers(List<ImportQuestion> qs) {
    final lines = [
      for (final (i, q) in qs.indexed)
        if (_answers[i] case final a? when a.isNotEmpty) '${q.text} → ${a.join(', ')}',
    ];
    if (lines.isNotEmpty) _submit(lines.join('\n'));
  }

  /// Dòng có câu hỏi của AI (để tô trong bảng xem gốc).
  Map<ImportRef, String?> get _marks => {
    for (final m in _c.session.messages)
      for (final q in m.questions) ?q.sourceRef: q.severity,
  };

  void _openDocs() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ImportDocumentsScreen(repo: widget.repo, importId: _c.id, files: _c.files, marks: _marks),
    ),
  );

  void _openRef(ImportRef ref) {
    final file = _c.files.value.where((f) => f.id == ref.fileId).firstOrNull;
    if (file == null) {
      context.toast('Tài liệu này không còn trong phiên');
      return;
    }
    openImportDocument(context, repo: widget.repo, importId: _c.id, file: file, marks: _marks, highlight: ref);
  }

  Future<void> _preview() async {
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ImportPreviewScreen(repo: widget.repo, session: _c.session, categories: widget.categories),
      ),
    );
    if (done == true && mounted) Navigator.pop(context, true);
  }

  static AiSeverity? _severity(String? s) => switch (s) {
    'error' => AiSeverity.error,
    'warning' => AiSeverity.warning,
    'info' => AiSeverity.info,
    _ => null,
  };

  List<Widget> _questions(int i, ImportMessage m, List<ImportQuestion> qs) {
    final live = i == _c.session.messages.length - 1 && qs.isNotEmpty;
    return [
      for (final (k, q) in m.questions.indexed)
        AiQuestionBlock(
          key: ValueKey('ai-q-$i-$k'),
          text: q.text,
          options: q.options,
          multi: q.multi,
          selected: live ? (_answers[k] ?? const {}) : const {},
          onChanged: live
              ? (v) => setState(() {
                  if (v.isEmpty) {
                    _answers.remove(k);
                  } else {
                    _answers[k] = v;
                  }
                  if (_otherFor == k) _otherFor = null;
                })
              : null,
          onOther: live
              ? () {
                  setState(() => _otherFor = k);
                  _input.text =
                      (_answers[k] ?? const <String>{}).where((v) => !q.options.contains(v)).firstOrNull ?? '';
                  _focus.requestFocus();
                }
              : null,
          otherActive: live && _otherFor == k,
          sourceRef: q.sourceRef,
          severity: _severity(q.severity),
          onSourceTap: q.sourceRef == null ? null : (_) => _openRef(q.sourceRef!),
        ),
      if (live)
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            key: const Key('ai-send-answers'),
            style: FilledButton.styleFrom(backgroundColor: ColorName.primary),
            onPressed: _answers.isEmpty ? null : () => _sendAnswers(qs),
            icon: Icon(Icons.send_rounded, size: 16.sp),
            label: Text('Gửi trả lời (${_answers.length}/${qs.length})'),
          ),
        ),
      if (m.dropped.isNotEmpty)
        AppText(
          'Hệ thống đã bỏ ${m.dropped.length} gợi ý không hợp lệ của AI',
          fontSize: 12,
          textAlign: TextAlign.left,
          textColor: Colors.orange.shade800,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = _c.session;
    final msgs = s.messages;
    final qs = _lastQuestions;
    final files = _c.files.value;
    return AiChatScaffold(
      title: 'Nhập vật liệu qua AI',
      subtitle: files.isEmpty ? 'Chưa có tài liệu' : '${files.length} tài liệu${_c.reading ? ' · đang đọc' : ''}',
      actions: [
        IconButton(
          key: const Key('ai-history'),
          tooltip: 'Phiên nhập',
          onPressed: _history,
          icon: Icon(Icons.history_rounded, size: 22.sp, color: ColorName.gray55),
        ),
        if (files.isNotEmpty)
          // Gọn để thanh đầu không tràn trên màn hẹp: biểu tượng tài liệu + số file.
          IconButton(
            key: const Key('ai-docs'),
            tooltip: 'Tài liệu (${files.length})',
            onPressed: _openDocs,
            icon: Badge(
              label: Text('${files.length}'),
              backgroundColor: ColorName.primary,
              child: Icon(Icons.folder_open_outlined, size: 22.sp, color: ColorName.primary),
            ),
          ),
      ],
      body: Column(
        children: [
          if (s.total > 0) _TableStrip(session: s, onOpen: _preview),
          if (_panel && !s.committed)
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: 0.42.sh),
              child: ImportUploadPanel(
                key: const Key('ai-upload-panel'),
                controller: _c,
                onClose: () => setState(() => _panel = false),
                onPick: _c.canChangeFiles ? _pick : null,
                onCamera: _camera,
              ),
            ),
          if (_resume case final r? when msgs.isEmpty && files.isEmpty)
            ImportResumeCard(session: r, onOpen: () => _openSession(r.id)),
          Expanded(
            child: ListView(
              key: const Key('ai-import-list'),
              controller: _scroll,
              padding: EdgeInsets.fromLTRB(14.w, 10.h, 14.w, 12.h),
              children: [
                const AiSystemNote(
                  text:
                      'AI chỉ ghép cột và điền theo lời bạn; giá phải lấy từ file, từ con số bạn nói, hoặc giá tham '
                      'khảo Sở XD. Mọi thứ hiện ở bảng để bạn soát trước khi nhập.',
                ),
                if (msgs.isEmpty && files.isEmpty)
                  const AiMessageBubble(
                    text:
                        'Chào bạn. Tải bảng giá (Excel, CSV, PDF hoặc ảnh chụp) để mình đọc và ghép cột, hoặc hỏi mình '
                        'về cách nhập vật liệu trước.',
                  ),
                for (final (i, m) in msgs.indexed)
                  AiMessageBubble(
                    key: ValueKey('ai-msg-$i'),
                    fromUser: m.fromUser,
                    text: m.text,
                    at: m.at,
                    children: _questions(i, m, qs),
                  ),
                if (_c.pending case final p?) AiMessageBubble(fromUser: true, text: p.text, at: p.at),
                if (_c.busy)
                  AiLiveTurn(turn: _c.turn, typingLabel: _c.reading ? 'AI đang đọc tài liệu…' : 'AI đang trả lời…'),
                if (_c.error case final e?) AiSystemNote(text: e, icon: Icons.error_outline),
                if (s.ready && !_c.busy)
                  AiResultCard(
                    key: const Key('ai-ready'),
                    title: 'Bảng đã sẵn sàng',
                    icon: Icons.task_alt,
                    action: AppButton(
                      key: const Key('ai-open-table'),
                      title: 'Xem bảng & nhập',
                      height: 42,
                      style: const AppButtonStyle(backgroundColor: ColorName.primary, radius: 30),
                      onPressed: _preview,
                    ),
                    child: AppText(
                      '${s.okCount}/${s.total} dòng nhập được. Xem lại bảng rồi bấm Nhập.',
                      fontSize: 13,
                      textAlign: TextAlign.left,
                      textColor: ColorName.gray55,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
      composer: AiComposer(
        controller: _input,
        focusNode: _focus,
        enabled: !_c.busy && !s.committed,
        hintText: files.isEmpty
            ? 'Hỏi về vật liệu, định dạng file…'
            : 'VD: dòng gạch chống trơn giá 150k · bỏ các dòng sơn',
        onAttach: s.committed ? null : () => setState(() => _panel = true),
        answering: _otherFor != null && _otherFor! < qs.length ? qs[_otherFor!].text : null,
        onCancelAnswer: () => setState(() {
          _otherFor = null;
          _input.clear();
        }),
        onSend: _submit,
      ),
    );
  }
}

/// Dải trên cùng: bao nhiêu dòng nhập được, bấm xem bảng.
class _TableStrip extends StatelessWidget {
  const _TableStrip({required this.session, required this.onOpen});
  final ImportSession session;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final frac = s.total == 0 ? 0.0 : s.okCount / s.total;
    return Material(
      color: ColorName.grayF3,
      child: InkWell(
        key: const Key('ai-table-strip'),
        onTap: onOpen,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16.w, 8.h, 8.w, 8.h),
          child: Row(
            children: [
              Icon(Icons.table_chart_outlined, color: ColorName.primary, size: 22.sp),
              SizedBox(width: 10.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 5.h,
                  children: [
                    AppText(
                      '${s.okCount}/${s.total} dòng nhập được',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      textAlign: TextAlign.left,
                    ),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4.r),
                      child: LinearProgressIndicator(
                        value: frac,
                        minHeight: 6,
                        backgroundColor: ColorName.grayE8,
                        color: frac == 1 ? const Color(0xFF16A34A) : const Color(0xFFF59E0B),
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: onOpen,
                child: const AppText('Xem bảng', fontSize: 13, textColor: ColorName.primary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
