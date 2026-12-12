import 'package:flutter/material.dart';

import '../../../core/di/injector.dart';
import '../../../common/utils/money.dart';
import '../../../core/i18n/labels.dart';
import '../../rooms/data/rooms_repository.dart';
import '../../rooms/domain/room.dart';
import '../data/estimates_repository.dart';

const surfaceLabel = {'floor': 'Sàn', 'wall': 'Tường', 'ceiling': 'Trần'};

/// C2 + D2 (thợ): chọn công việc cho từng bề mặt của phòng đã đo → estimator tính → lưu dự toán.
class EstimatesTab extends StatefulWidget {
  const EstimatesTab({super.key, required this.projectId, this.canEdit = true, this.onCreateQuote});
  final String projectId;

  /// Chỉ tính dự toán mới / lập báo giá trước khi ký.
  final bool canEdit;

  /// Bước báo giá: tạo báo giá nháp từ dự toán đã chọn.
  final Future<void> Function(Json estimate)? onCreateQuote;

  @override
  State<EstimatesTab> createState() => _EstimatesTabState();
}

class _EstimatesTabState extends State<EstimatesTab> {
  final _repo = getIt<EstimatesRepository>();
  List<Room> _rooms = [];
  List<Json> _works = [];
  List<Json> _estimates = [];
  final Map<String, EstimateSelection> _sel = {};
  final _markup = [TextEditingController(text: '10'), TextEditingController(text: '8'), TextEditingController(text: '10')];
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rooms = await getIt<RoomsRepository>().list(widget.projectId);
    final cat = await _repo.catalog(widget.projectId);
    final ests = await _repo.list(widget.projectId);
    if (!mounted) return;
    setState(() {
      _error = null;
      rooms.when(ok: (v) => _rooms = v.where((r) => r.measurement?.areas != null).toList(), err: (e) => _error = e.message);
      cat.when(ok: (v) => _works = [for (final w in v['items'] as List) w as Json], err: (e) => _error = e.message);
      ests.when(ok: (v) => _estimates = v, err: (e) => _error = e.message);
    });
  }

  String _key(String roomId, Json w) => '$roomId:${w['surface']}:${w['work']}';

  String _qty(Room r, String surface) {
    final a = r.measurement!.areas!;
    return switch (surface) { 'floor' => a['floorM2'], 'ceiling' => a['ceilingM2'], _ => a['wallNetM2'] } as String;
  }

  Future<void> _override(EstimateSelection s, Json work) async {
    final mats = [for (final m in work['materials'] as List) m as Json];
    if (mats.isEmpty) return;
    var mat = mats.first;
    final c = [TextEditingController(), TextEditingController(), TextEditingController(), TextEditingController()];
    void fill(Json m) {
      final p = (s.overrides[m['id']] ?? m['price']) as Json?;
      for (final (i, k) in const ['min', 'median', 'max'].indexed) {
        c[i].text = '${p?[k] ?? ''}';
      }
      c[3].text = (s.overrides[m['id']]?['reason'] as String?) ?? '';
    }

    fill(mat);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Ghi đè đơn giá vật liệu'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<Json>(
              initialValue: mat,
              decoration: const InputDecoration(labelText: 'Vật liệu'),
              items: [for (final m in mats) DropdownMenuItem(value: m, child: Text('${m['id']} (${m['unit']})'))],
              onChanged: (m) => set(() {
                mat = m ?? mat;
                fill(mat);
              }),
            ),
            for (final (i, l) in const ['Thấp nhất', 'Trung bình', 'Cao nhất'].indexed)
              TextField(controller: c[i], keyboardType: TextInputType.number, decoration: InputDecoration(labelText: '$l (đ/${mat['unit']})')),
            TextField(controller: c[3], decoration: const InputDecoration(labelText: 'Lý do (bắt buộc)')),
          ]),
          actions: [
            TextButton(
                onPressed: () {
                  s.overrides.remove(mat['id']);
                  Navigator.pop(ctx, true);
                },
                child: const Text('Bỏ ghi đè')),
            FilledButton(
              onPressed: () {
                final v = [for (final x in c.take(3)) int.tryParse(x.text.replaceAll(RegExp(r'[.\s,]'), ''))];
                if (v.contains(null) || c[3].text.trim().isEmpty) return;
                s.overrides[mat['id'] as String] = {'min': v[0], 'median': v[1], 'max': v[2], 'reason': c[3].text.trim()};
                Navigator.pop(ctx, true);
              },
              child: const Text('Lưu'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) setState(() {});
  }

  Future<void> _calc() async {
    setState(() => _busy = true);
    final m = [for (final c in _markup) num.tryParse(c.text.replaceAll(',', '.')) ?? 0];
    final r = await _repo.create(widget.projectId, _sel.values.toList(), overheadPct: m[0], profitPct: m[1], vatPct: m[2]);
    if (!mounted) return;
    setState(() => _busy = false);
    r.when(
      ok: (e) {
        _sel.clear();
        _showEstimate(e);
        _load();
      },
      err: (e) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message))),
    );
  }

  void _showEstimate(Json e) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => EstimateView(estimate: e, onCreateQuote: widget.canEdit ? widget.onCreateQuote : null),
      );

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(12), children: [
          if (_error != null) ListTile(leading: const Icon(Icons.error_outline), title: Text(_error!)),
          if (_rooms.isEmpty) const ListTile(title: Text('Chưa có ${L.areaLower} nào có số đo đã xác nhận (tab ${L.area}).')),
          for (final r in _rooms)
            Card(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                ListTile(title: Text(r.name), subtitle: Text(r.measurement!.dims)),
                for (final w in _works)
                  if (widget.canEdit) _workRow(r, w),
              ]),
            ),
          if (_rooms.isNotEmpty && widget.canEdit) ...[
            const SizedBox(height: 8),
            Row(children: [
              for (final (i, l) in const ['Chi phí chung %', 'Lợi nhuận %', 'VAT %'].indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: TextField(controller: _markup[i], decoration: InputDecoration(labelText: l))),
              ],
            ]),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _sel.isEmpty || _busy ? null : _calc,
              icon: const Icon(Icons.calculate_outlined),
              label: Text(_busy ? 'Đang tính…' : 'Tính dự toán (${_sel.length} hạng mục)'),
            ),
          ],
          const Divider(height: 32),
          Text('Dự toán đã lưu', style: Theme.of(context).textTheme.titleMedium),
          if (_estimates.isEmpty) const ListTile(title: Text('Chưa có.')),
          for (final e in _estimates)
            ListTile(
              leading: const Icon(Icons.request_quote_outlined),
              title: Text(vnd((e['result']['totals']['total'] as Json)['median'] as num)),
              subtitle: Text('${(e['items'] as List).length} hạng mục · ${(e['createdAt'] as String).substring(0, 16).replaceFirst('T', ' ')}'),
              onTap: () => _showEstimate(e),
            ),
        ]),
      );

  Widget _workRow(Room r, Json w) {
    final k = _key(r.id, w);
    final s = _sel[k];
    return CheckboxListTile(
      dense: true,
      value: s != null,
      onChanged: (v) => setState(() => v == true
          ? _sel[k] = EstimateSelection(roomId: r.id, surface: w['surface'] as String, work: w['work'] as String)
          : _sel.remove(k)),
      title: Text('${surfaceLabel[w['surface']]}: ${w['normName']}'),
      subtitle: Text('${_qty(r, w['surface'] as String)} ${w['unit']}'
          '${s != null && s.overrides.isNotEmpty ? ' · ghi đè: ${s.overrides.keys.join(', ')}' : ''}'),
      secondary: s == null
          ? null
          : IconButton(tooltip: 'Ghi đè giá', icon: const Icon(Icons.edit_note), onPressed: () => _override(s, w)),
    );
  }
}

/// Chi tiết 1 dự toán: từng dòng + tổng (min/median/max) + cảnh báo giá.
class EstimateView extends StatelessWidget {
  const EstimateView({super.key, required this.estimate, this.onCreateQuote});
  final Json estimate;
  final Future<void> Function(Json estimate)? onCreateQuote;

  @override
  Widget build(BuildContext context) {
    final res = estimate['result'] as Json;
    final t = res['totals'] as Json;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      builder: (_, ctl) => ListView(controller: ctl, padding: const EdgeInsets.all(16), children: [
        Text('Dự toán ${res['region']} ${res['period']}', style: Theme.of(context).textTheme.titleLarge),
        for (final w in res['warnings'] as List)
          Text('⚠ $w', style: const TextStyle(color: Colors.orange)),
        const Divider(),
        for (final l in res['lines'] as List)
          ListTile(
            dense: true,
            title: Text('${l['room']} · ${surfaceLabel[l['surface']]} · ${l['label'] ?? l['normName']}'),
            subtitle: Text('${l['quantity']} ${l['unit']} · ${l['normCode']}'),
            trailing: Text(vnd((l['directCost'] as Json)['median'] as num)),
          ),
        const Divider(),
        for (final (k, label) in const [
          ('direct', 'Trực tiếp'),
          ('overhead', 'Chi phí chung'),
          ('profit', 'Lợi nhuận'),
          ('vat', 'VAT'),
          ('total', 'TỔNG'),
        ])
          ListTile(dense: true, title: Text(label), trailing: Text(vndRange(t[k] as Json))),
        if (onCreateQuote != null) ...[
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: () async {
              Navigator.pop(context);
              await onCreateQuote!(estimate);
            },
            icon: const Icon(Icons.description_outlined),
            label: const Text('Lập báo giá từ dự toán này'),
          ),
        ],
      ]),
    );
  }
}
