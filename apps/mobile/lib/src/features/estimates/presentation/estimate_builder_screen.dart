import 'dart:async';
import 'package:flutter/material.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/result/result.dart';
import '../../rooms/data/rooms_repository.dart';
import '../../rooms/domain/room.dart';
import '../data/estimates_repository.dart';
import '../../assistant/domain/assistant.dart';
import '../../assistant/presentation/assistant_chat_screen.dart' show openAssistantChat;

import 'work_picker_screen.dart';
import 'work_detail_sheet.dart';
import 'work_labels.dart';

/// C2 + D2 [2.5]: lập dự toán theo khu vực và Việc chung. Khối lượng lấy từ số đo hoặc thợ nhập, tiền do estimator tính.
/// [assistantLines]: vật liệu chat AI đề xuất, chọn sẵn khi mở. Lưu xong trả về dự toán vừa lưu.
class EstimateBuilderScreen extends StatefulWidget {
  const EstimateBuilderScreen({super.key, required this.projectId, this.assistantLines});
  final String projectId;
  final List<ProposalLine>? assistantLines;

  @override
  State<EstimateBuilderScreen> createState() => _EstimateBuilderScreenState();
}

class _EstimateBuilderScreenState extends State<EstimateBuilderScreen> {
  final _repo = getIt<EstimatesRepository>();

  late final _loader = AsyncLoader<List<Room>>(
    () => getIt<RoomsRepository>().list(widget.projectId),
    cacheKey: 'estimate-rooms:${widget.projectId}',
    cache: getIt<SwrCache>(),
    tasks: getIt<BackgroundTasks>(),
    label: 'Tải khu vực',
  );
  final _sel = <String, EstimateSelection>{};
  final _preview = <String, Json>{};
  final _markup = [
    for (final value in ['10', '8', '10']) TextEditingController(text: value),
  ];
  final _name = TextEditingController();
  Timer? _timer;
  int _revision = 0;
  bool _busy = false, _calculating = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loader.addListener(_roomsReady);
    _loader.load();
  }

  void _roomsReady() {
    if (!mounted || _loader.data == null) return;
    _loader.removeListener(_roomsReady);
    setState(() {});
    if (widget.assistantLines != null) _applyAssistant(widget.assistantLines!);
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in [..._markup, _name]) {
      c.dispose();
    }
    _loader.dispose();
    super.dispose();
  }

  String? _measured(EstimateSelection s) {
    final room = _loader.data?.where((r) => r.id == s.roomId).firstOrNull;
    final key = const {'floor': 'floorM2', 'wall': 'wallNetM2', 'ceiling': 'ceilingM2'}[s.surface];
    return key == null ? null : room?.measurement?.areas?[key]?.toString();
  }

  bool _valid(EstimateSelection s) {
    final value = s.quantity ?? _measured(s) ?? '';
    return RegExp(r'^(?:\d{1,6}(?:\.\d{1,3})?|1000000(?:\.0{1,3})?)$').hasMatch(value) &&
        value.contains(RegExp('[1-9]'));
  }

  void _refresh() {
    _timer?.cancel();
    final revision = ++_revision;
    final items = _sel.values.where(_valid).toList();
    setState(() {
      _preview.clear();
      _error = null;
      _calculating = items.isNotEmpty;
    });
    if (items.isEmpty) return;
    _timer = Timer(const Duration(milliseconds: 500), () async {
      final result = await _repo.preview(widget.projectId, items);
      if (!mounted || revision != _revision) return;
      setState(() {
        _calculating = false;
        result.when(
          ok: (v) {
            final lines = (v['lines'] as List).cast<Json>();
            for (final (index, line) in lines.indexed) {
              _preview[items[index].key] = line;
            }
          },
          err: (e) => _error = e.message,
        );
      });
    });
  }

  Future<void> _pick(Room? room) async {
    final picked = await Navigator.push<List<EstimateSelection>>(
      context,
      MaterialPageRoute(
        builder: (_) => WorkPickerScreen(projectId: widget.projectId, roomId: room?.id, existing: _sel.keys.toSet()),
      ),
    );
    if (!mounted || picked == null) return;
    for (final s in picked) {
      _sel.putIfAbsent(s.key, () => s);
    }
    _refresh();
  }

  Future<void> _openAssistant() async {
    final lines = await openAssistantChat(context, widget.projectId);
    if (mounted && lines != null) await _applyAssistant(lines);
  }

  /// Các khoá cũ như tile cần tra mã định mức. Proposal cũ có thể còn dùng mã đại diện.
  Future<void> _applyAssistant(List<ProposalLine> lines) async {
    setState(() => _busy = true);
    try {
      final legacy = <String, String>{};
      if (lines.any((l) => !l.work.contains('.'))) {
        final catalog = await _repo.catalog(widget.projectId);
        if (!mounted) return;
        if (catalog case Err(:final error)) return context.toast(error.message);
        for (final w in (catalog as Ok<Json>).value['items'] as List) {
          legacy["${w['surface']}:${w['work']}"] = w['normCode'];
        }
      }
      String code(ProposalLine l) => legacy['${l.surface}:${l.work}'] ?? l.work;
      final details = <String, Json>{};
      final codes = lines.map(code).toSet();
      final results = await Future.wait([for (final c in codes) _repo.workDetail(widget.projectId, c)]);
      if (!mounted) return;
      for (final (i, r) in results.indexed) {
        if (r case Err(:final error)) return context.toast(error.message);
        details[codes.elementAt(i)] = (r as Ok<Json>).value;
      }
      var applied = 0;
      for (final l in lines) {
        final m = l.material;
        if (m == null || !_loader.data!.any((r) => r.id == l.roomId)) continue;
        final item = details[code(l)]!;
        final rows = (item['resources'] as List).cast<Json>().where((r) => r['categoryId'] == m.categoryId);
        final resource = rows.where((r) => r['id'] == l.resourceId).firstOrNull ?? rows.firstOrNull;
        if (resource == null) continue;
        final id = resource['id'] as String;
        final choice = EstimateSelection(
          roomId: l.roomId,
          surface: l.surface,
          work: l.work,
          label: unitLabel(item['label']),
          code: code(l),
          unit: item['unit'],
        );
        final s = _sel.putIfAbsent(choice.key, () => choice);
        s.materials[id] = m;
        s.overrides.remove(id);
        applied++;
      }
      _refresh();
      context.toast('Đã chọn $applied/${lines.length} vật liệu. Kiểm tra trước khi lưu.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _calc() async {
    setState(() => _busy = true);
    final m = [for (final c in _markup) num.tryParse(c.text.replaceAll(',', '.')) ?? 0];
    final name = _name.text.trim();
    final r = await _repo.create(
      widget.projectId,
      _sel.values.toList(),
      overheadPct: m[0],
      profitPct: m[1],
      vatPct: m[2],
      name: name.isEmpty ? null : name,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    r.when(
      ok: (e) => Navigator.of(context).pop(e),
      err: (e) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message))),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF8F8F8),
    appBar: AppPageHeader(
      title: 'Dự toán mới',
      actions: [
        AppButton(
          key: const Key('open-assistant'),
          title: 'Chat AI',
          width: 100,
          height: 35,
          buttonType: ButtonType.outline,
          prefixIcon: const Icon(Icons.auto_awesome, size: 18, color: ColorName.primary),
          onPressed: _busy || _loader.data == null ? null : _openAssistant,
        ),
      ],
    ),
    body: AsyncView(
      loader: _loader,
      skeleton: const SkeletonList.cards(count: 2, lines: 5),

      builder: (_, rooms) => AbsorbPointer(
        absorbing: _busy,
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            for (final room in rooms) _card(room),
            _card(null),
            if (_calculating) const LinearProgressIndicator(),
            if (_error != null) ...[Text(_error!), TextButton(onPressed: _refresh, child: const Text('Thử lại'))],
            const SizedBox(height: 8),
            Row(
              children: [
                for (final (i, l) in const ['Chi phí chung %', 'Lợi nhuận %', 'VAT %'].indexed) ...[
                  if (i > 0) const SizedBox(width: UIConst.fieldGap),
                  Expanded(
                    child: TextField(
                      controller: _markup[i],
                      decoration: InputDecoration(labelText: l),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: UIConst.fieldGap),
            TextField(
              maxLength: 60,
              controller: _name,
              decoration: const InputDecoration(labelText: 'Tên phương án (tuỳ chọn, vd. Cơ bản, Cao cấp)'),
            ),
            const SizedBox(height: 12),
            AppButton(
              key: const Key('calc-estimate'),
              title: _busy ? 'Đang tính…' : 'Tính và lưu dự toán (${_sel.length} hạng mục)',
              isLoading: _busy,
              isButtonDisabled: !_canSave,
              onPressed: _canSave ? _calc : null,
            ),
          ],
        ),
      ),
    ),
  );

  bool get _canSave => !_busy && _sel.isNotEmpty && _sel.values.every(_valid);

  Widget _card(Room? room) => Card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          title: Text(room?.name ?? 'Việc chung', style: Theme.of(context).textTheme.titleMedium),
          subtitle: room == null
              ? null
              : Text(room.measurement?.areas == null ? 'Chưa có số đo, nhập tay' : room.measurement!.dims),
        ),
        for (final s in _sel.values.where((s) => s.roomId == room?.id)) _line(s),
        TextButton.icon(
          key: Key('add-${room?.id ?? "chung"}'),
          onPressed: () => _pick(room),
          icon: const Icon(Icons.add),
          label: const Text('Thêm việc'),
        ),
      ],
    ),
  );

  Widget _line(EstimateSelection s) {
    final preview = _preview[s.key];
    final values = (preview?['resources'] as List? ?? []).cast<Json>();
    final measured = _measured(s);
    return Padding(
      key: ValueKey(s.key),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(),
          Row(
            children: [
              Expanded(child: Text(s.roomId == null ? s.label : '${surfaceLabel[s.surface]} · ${s.label}')),
              IconButton(
                tooltip: 'Bỏ việc',
                icon: const Icon(Icons.close),
                onPressed: () {
                  _sel.remove(s.key);
                  _refresh();
                },
              ),
            ],
          ),
          TextFormField(
            key: Key('qty-${s.key}'),
            initialValue: s.quantity ?? measured,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Khối lượng',
              suffixText: unitLabel(s.unit),
              errorText: _valid(s) ? null : 'Nhập số dương ≤ 1.000.000, tối đa 3 số lẻ',
            ),
            onChanged: (v) {
              final qty = v.trim().replaceAll(',', '.').replaceFirst(RegExp(r'^0+(?=[0-9])'), '');
              // Dù bằng diện tích cũ, khối lượng do thợ nhập là một lựa chọn thủ công.
              s.quantity = qty;
              _refresh();
            },
          ),
          for (final entry in s.materials.entries) ...[
            Text(entry.value.name),
            for (final r in values.where((r) => r['id'] == entry.key))
              if (r['material']?['diffVsMedian'] != null)
                Text("Chênh với giá giữa ${vnd(r['material']['diffVsMedian'])}"),
          ],
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (preview != null) Text("Tạm tính ${vnd(preview['directCost']['median'])}"),
              if (_calculating && _valid(s)) const Text('Đang tính…'),
              TextButton(
                onPressed: () => showWorkDetail(context, widget.projectId, s.code, selection: s, onChanged: _refresh),
                child: const Text('Chi tiết và sửa giá'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
