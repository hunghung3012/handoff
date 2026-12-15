import 'package:flutter/material.dart';

import '../../common/common.dart';
import '../../core/di/injector.dart';
import '../../core/network/api_client.dart';
import '../../core/result/result.dart';

typedef Json = Map<String, dynamic>;

class AcceptanceRepository {
  AcceptanceRepository(this._api);
  final ApiClient _api;

  Future<Result<List<Json>>> list(String projectId) =>
      _api.get('/v1/projects/$projectId/punch-items', (j) => [for (final i in j['items'] as List) i as Json]);

  Future<Result<Json>> add(String projectId, String note, {String? location}) => _api.post(
      '/v1/projects/$projectId/punch-items', {'note': note, 'location': ?location}, (j) => j as Json);

  /// fix (thợ, kèm ghi chú) | close | reopen (khách)
  Future<Result<Json>> act(String id, String action, {String? note}) =>
      _api.post('/v1/punch-items/$id/$action', {'note': ?note}, (j) => j as Json);

  /// handover (khách) | close | cancel (thợ)
  Future<Result<Json>> project(String projectId, String action) =>
      _api.post('/v1/projects/$projectId/$action', {}, (j) => j as Json);
}

const punchStatusLabel = {'open': 'Chưa sửa', 'fixed': 'Thợ báo đã sửa', 'closed': 'Đã đóng'};

/// H1: punch list khi nghiệm thu → khách nhận bàn giao → bảo hành → thợ đóng dự án.
class AcceptanceTab extends StatefulWidget {
  const AcceptanceTab({super.key, required this.projectId, required this.isContractor, required this.project, this.onChanged});
  final String projectId;
  final bool isContractor;
  final Json? project;
  final VoidCallback? onChanged;
  @override
  State<AcceptanceTab> createState() => _AcceptanceTabState();
}

class _AcceptanceTabState extends State<AcceptanceTab> {
  final _repo = getIt<AcceptanceRepository>();
  late final _loader = AsyncLoader<List<Json>>(
    () => _repo.list(widget.projectId),
    cacheKey: 'punch-items:${widget.projectId}',
    cache: getIt<SwrCache>(),
    tasks: getIt<BackgroundTasks>(),
    label: 'Tải nghiệm thu',
  );
  List<Json> get _items => _loader.data ?? const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _loader.dispose();
    super.dispose();
  }

  Future<void> _load() => _loader.load();

  Future<void> _after(Result<Json> r, String ok, {bool projectChanged = false}) async {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.when(ok: (_) => ok, err: (e) => e.message))));
    if (projectChanged) r.when(ok: (_) => widget.onChanged?.call(), err: (_) {});
    await _load();
  }

  Future<List<String>?> _ask(String title, List<String> labels) {
    final cs = [for (final _ in labels) TextEditingController()];
    return showDialog<List<String>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final (i, l) in labels.indexed) TextField(controller: cs[i], decoration: InputDecoration(labelText: l)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, [for (final c in cs) c.text.trim()]), child: const Text('OK')),
        ],
      ),
    );
  }

  Future<void> _add() async {
    final v = await _ask('Ghi lỗi cần sửa', ['Mô tả lỗi', 'Vị trí (tuỳ chọn)']);
    if (v == null || v[0].isEmpty) return;
    await _after(await _repo.add(widget.projectId, v[0], location: v[1].isEmpty ? null : v[1]), 'Đã ghi lỗi');
  }

  Future<void> _fix(Json it) async {
    final v = await _ask('Đã sửa: ${it['note']}', ['Ghi chú sửa (tuỳ chọn)']);
    if (v == null) return;
    await _after(await _repo.act(it['id'] as String, 'fix', note: v[0].isEmpty ? null : v[0]), 'Đã báo khách');
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.project;
    final st = p?['status'] as String?;
    final isClient = !widget.isContractor;
    return Scaffold(
      body: AsyncView(
        loader: _loader,
        skeleton: const SkeletonList.tiles(count: 4),
        builder: (_, _) => ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 80), children: [
          if (st == 'warranty' || st == 'closed')
            Card(
              child: ListTile(
                leading: const Icon(Icons.verified_outlined),
                title: Text('Bảo hành tới ${(p!['warrantyUntil'] as String?)?.substring(0, 10) ?? '?'}'),
                subtitle: Text('Bàn giao ngày ${(p['handedOverAt'] as String?)?.substring(0, 10) ?? '?'}'),
              ),
            ),
          if (_items.isEmpty) const ListTile(title: Text('Chưa có lỗi nào được ghi.')),
          for (final it in _items)
            Card(
              child: ListTile(
                title: Text('#${it['seq']} ${it['note']}'),
                subtitle: Text([
                  punchStatusLabel[it['status']] ?? '${it['status']}',
                  if (it['location'] != null) it['location'],
                  if (it['fixNote'] != null) 'thợ: ${it['fixNote']}',
                  if ((it['reopenCount'] as num) > 0) 'mở lại ${it['reopenCount']} lần',
                ].join(' · ')),
                trailing: switch ((widget.isContractor, it['status'])) {
                  (true, 'open') => FilledButton(onPressed: () => _fix(it), child: const Text('Đã sửa')),
                  (false, 'fixed') => Wrap(spacing: 4, children: [
                      FilledButton(
                          onPressed: () async => _after(await _repo.act(it['id'] as String, 'close'), 'Đã đóng'),
                          child: const Text('Đạt')),
                      TextButton(
                          onPressed: () async => _after(await _repo.act(it['id'] as String, 'reopen'), 'Đã mở lại'),
                          child: const Text('Chưa đạt')),
                    ]),
                  (_, 'closed') => const Icon(Icons.check_circle, color: Colors.green),
                  _ => null,
                },
              ),
            ),
          const SizedBox(height: 12),
          if (isClient && st == 'acceptance')
            FilledButton.icon(
              icon: const Icon(Icons.handshake_outlined),
              label: const Text('Nhận bàn giao (mọi lỗi đã đóng)'),
              onPressed: () async =>
                  _after(await _repo.project(widget.projectId, 'handover'), 'Đã nhận bàn giao', projectChanged: true),
            ),
          if (widget.isContractor && st == 'warranty')
            OutlinedButton.icon(
              icon: const Icon(Icons.lock_outline),
              label: const Text('Đóng dự án (hết bảo hành → thu đợt giữ lại)'),
              onPressed: () async => _after(await _repo.project(widget.projectId, 'close'), 'Đã đóng dự án', projectChanged: true),
            ),
          if (widget.isContractor && (st == 'surveying' || st == 'quoted'))
            TextButton.icon(
              icon: const Icon(Icons.cancel_outlined),
              label: const Text('Huỷ dự án'),
              onPressed: () async => _after(await _repo.project(widget.projectId, 'cancel'), 'Đã huỷ', projectChanged: true),
            ),
        ]),
      ),
      floatingActionButton: isClient && (st == 'in_progress' || st == 'acceptance')
          ? FloatingActionButton.extended(heroTag: 'fab-acceptance', onPressed: _add, icon: const Icon(Icons.report_outlined), label: const Text('Ghi lỗi'))
          : null,
    );
  }
}
