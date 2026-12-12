import 'package:flutter/material.dart';

import '../../../core/di/injector.dart';
import '../../../common/utils/money.dart';
import '../../../core/result/result.dart';
import '../../estimates/presentation/estimates_tab.dart' show surfaceLabel;
import '../data/payments_repository.dart';

const milestoneStatusLabel = {
  'upcoming': 'Chưa tới mốc',
  'due': 'Đến hạn',
  'overdue': 'Quá hạn',
  'client_paid': 'Khách báo đã trả',
  'confirmed': 'Thợ đã nhận',
};

String _date(Object? iso) => iso == null ? '' : (iso as String).substring(0, 10);

Future<void> _run(BuildContext context, Future<Result<Json>> call, String ok, VoidCallback after) async {
  final r = await call;
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.when(ok: (_) => ok, err: (e) => e.message))));
  after();
}

/// G1–G3: lịch đợt thanh toán. Khách báo đã trả, thợ xác nhận.
class PaymentsTab extends StatefulWidget {
  const PaymentsTab({super.key, required this.projectId, required this.isContractor, this.onChanged});
  final String projectId;
  final bool isContractor;
  final VoidCallback? onChanged;
  @override
  State<PaymentsTab> createState() => _PaymentsTabState();
}

class _PaymentsTabState extends State<PaymentsTab> {
  final _repo = getIt<PaymentsRepository>();
  List<Json> _items = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await _repo.milestones(widget.projectId);
    if (!mounted) return;
    setState(() => r.when(ok: (v) => (_items = v, _error = null), err: (e) => _error = e.message));
  }

  Future<void> _pay(Json m) async {
    final c = TextEditingController();
    final note = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Báo đã trả: ${m['name']}'),
        content: TextField(controller: c, decoration: const InputDecoration(labelText: 'Ghi chú (ngân hàng, mã giao dịch…)')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Đã chuyển')),
        ],
      ),
    );
    if (note == null || !mounted) return;
    await _run(context, _repo.pay(m['id'] as String, note: note.isEmpty ? null : note), 'Đã báo thợ', _load);
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(12), children: [
          if (_error != null) ListTile(leading: const Icon(Icons.error_outline), title: Text(_error!)),
          if (_items.isEmpty && _error == null) const ListTile(title: Text('Lịch thanh toán có sau khi khách duyệt báo giá.')),
          for (final m in _items)
            Card(
              child: ListTile(
                leading: CircleAvatar(child: Text('${m['seq']}')),
                title: Text('${m['name']}${m['percent'] != null ? ' (${m['percent']}%)' : ''} · ${vnd(m['amountVnd'] as num)}'),
                subtitle: Text([
                  milestoneStatusLabel[m['status']] ?? '${m['status']}',
                  if (m['dueAt'] != null && const ['due', 'overdue'].contains(m['status'])) 'hạn ${_date(m['dueAt'])}',
                  if (m['paidNote'] != null) 'ghi chú: ${m['paidNote']}',
                  if (m['retention'] == true) 'giữ lại bảo hành, trả khi đóng dự án',
                ].join(' · ')),
                trailing: switch ((widget.isContractor, m['status'])) {
                  (false, 'due' || 'overdue') => FilledButton(onPressed: () => _pay(m), child: const Text('Đã trả')),
                  (true, 'client_paid') => FilledButton(
                      onPressed: () => _run(context, _repo.confirm(m['id'] as String), 'Đã xác nhận', _load),
                      child: const Text('Đã nhận')),
                  (_, 'confirmed') => const Icon(Icons.check_circle, color: Colors.green),
                  (_, 'overdue') => const Icon(Icons.warning_amber, color: Colors.red),
                  _ => null,
                },
              ),
            ),
        ]),
      );
}

/// F1: % hoàn thành từng hạng mục (thợ kéo thanh trượt), % chung do estimator tính theo giá trị.
class ProgressTab extends StatefulWidget {
  const ProgressTab({super.key, required this.projectId, required this.isContractor, this.onChanged});
  final String projectId;
  final bool isContractor;
  final VoidCallback? onChanged;
  @override
  State<ProgressTab> createState() => _ProgressTabState();
}

class _ProgressTabState extends State<ProgressTab> {
  final _repo = getIt<PaymentsRepository>();
  Json? _p;
  String? _error;
  final Map<int, double> _edit = {};
  final _note = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await _repo.progress(widget.projectId);
    if (!mounted) return;
    setState(() {
      _edit.clear();
      r.when(ok: (v) => (_p = v, _error = null), err: (e) => _error = e.message);
    });
  }

  Future<void> _save() async {
    final r = await _repo.updateProgress(widget.projectId, Map.of(_edit), note: _note.text.trim().isEmpty ? null : _note.text.trim());
    if (!mounted) return;
    r.when(
      ok: (_) {
        _note.clear();
        widget.onChanged?.call();
      },
      err: (e) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message))),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(12), children: [
        if (_error != null) ListTile(leading: const Icon(Icons.info_outline), title: Text(_error!)),
        if (p != null) ...[
          Text('Hoàn thành chung: ${p['overallPct']}%', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          LinearProgressIndicator(value: (double.tryParse(p['overallPct'] as String) ?? 0) / 100, minHeight: 8),
          const SizedBox(height: 12),
          for (final l in p['lines'] as List) _line(l as Json),
          if (widget.isContractor) ...[
            TextField(controller: _note, decoration: const InputDecoration(labelText: 'Ghi chú nhật ký (tuỳ chọn)')),
            const SizedBox(height: 8),
            FilledButton(onPressed: _edit.isEmpty ? null : _save, child: Text('Lưu tiến độ (${_edit.length} thay đổi)')),
          ],
          const Divider(height: 32),
          Text('Nhật ký', style: Theme.of(context).textTheme.titleMedium),
          for (final h in p['history'] as List)
            ListTile(
              dense: true,
              title: Text('${_date(h['createdAt'])}: chung ${h['overallPct']}%'),
              subtitle: Text([
                for (final c in h['changes'] as List) 'hạng mục ${(c['index'] as int) + 1} → ${c['percent']}%',
                if (h['note'] != null) h['note'],
              ].join(' · ')),
            ),
        ],
      ]),
    );
  }

  Widget _line(Json l) {
    final i = l['index'] as int;
    final v = _edit[i] ?? (l['percent'] as num).toDouble();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${i + 1}. ${l['room']} · ${surfaceLabel[l['surface']]}: ${l['label'] ?? l['normName']} (${l['quantity']} ${l['unit']}) — ${v.round()}%'),
      if (widget.isContractor)
        Slider(value: v, max: 100, divisions: 20, label: '${v.round()}%', onChanged: (x) => setState(() => _edit[i] = x))
      else
        LinearProgressIndicator(value: v / 100),
    ]);
  }
}
