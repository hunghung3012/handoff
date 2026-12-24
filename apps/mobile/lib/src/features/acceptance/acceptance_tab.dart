import 'package:flutter/material.dart';

import '../../common/common.dart';
import '../../common/widgets/on_behalf_dialog.dart';
import '../../core/di/injector.dart';
import '../../core/network/api_client.dart';
import '../../core/photos/project_photos_repository.dart';
import '../../core/result/result.dart';
import 'review_section.dart';
import 'warranty_section.dart';

typedef Json = Map<String, dynamic>;

class AcceptanceRepository {
  AcceptanceRepository(this._api);
  final ApiClient _api;

  Future<Result<List<Json>>> list(String projectId) =>
      _api.get('/v1/projects/$projectId/punch-items', (j) => [for (final i in j['items'] as List) i as Json]);

  /// [photoId]: ảnh lỗi đã tải (ProjectPhotosRepository, kind handover).
  Future<Result<Json>> add(String projectId, String note, {String? location, String? photoId}) => _api.post(
      '/v1/projects/$projectId/punch-items', {'note': note, 'location': ?location, 'photoId': ?photoId}, (j) => j as Json);

  /// fix (thợ, kèm ghi chú + ảnh đã sửa) | close | reopen (khách)
  Future<Result<Json>> act(String id, String action, {String? note, String? photoId}) =>
      _api.post('/v1/punch-items/$id/$action', {'note': ?note, 'photoId': ?photoId}, (j) => j as Json);

  /// F1 [4]: handover (khách hoặc thợ xác nhận thay) | close | cancel (thợ).
  Future<Result<Json>> project(String projectId, String action, {Json? onBehalf}) =>
      _api.post('/v1/projects/$projectId/$action', {'onBehalf': ?onBehalf}, (j) => j as Json);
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
    if (projectChanged && (r is Ok<Json> || r is Err<Json> && r.error.status == 409)) {
      widget.onChanged?.call();
    }
    await _load();
  }

  /// Hộp nhập chữ + 1 ảnh (tải ngay lên, kind handover). Trả (các ô chữ, id ảnh?).
  Future<(List<String>, String?)?> _askWithPhoto(String title, List<String> labels, String photoLabel) async {
    final v = await showDialog<(List<String>, List<String>)>(
      context: context,
      builder: (_) => TextPhotoDialog(
        title: title, labels: labels, photoLabel: photoLabel, projectId: widget.projectId, kind: 'handover', maxPhotos: 1,
      ),
    );
    return v == null ? null : (v.$1, v.$2.firstOrNull);
  }

  Future<void> _add() async {
    final v = await _askWithPhoto('Ghi lỗi cần sửa', ['Mô tả lỗi', 'Vị trí (tuỳ chọn)'], 'Ảnh lỗi');
    if (v == null || v.$1[0].isEmpty) return;
    final (t, photoId) = v;
    await _after(await _repo.add(widget.projectId, t[0], location: t[1].isEmpty ? null : t[1], photoId: photoId), 'Đã ghi lỗi');
  }

  Future<void> _fix(Json it) async {
    final v = await _askWithPhoto('Đã sửa: ${it['note']}', ['Ghi chú sửa (tuỳ chọn)'], 'Ảnh đã sửa');
    if (v == null) return;
    final (t, photoId) = v;
    await _after(await _repo.act(it['id'] as String, 'fix', note: t[0].isEmpty ? null : t[0], photoId: photoId), 'Đã báo khách');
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
          if (p?['handoverOnBehalf'] case final Json evidence) OnBehalfLabel(evidence),
          if (st == 'warranty' || st == 'closed') ...[
            WarrantySection(
              key: ValueKey('warranty-$st'),
              projectId: widget.projectId,
              isContractor: widget.isContractor,
              canCreate: st == 'warranty',
            ),
            const Divider(height: 24),
            ReviewSection(key: ValueKey('review-$st'), projectId: widget.projectId, isContractor: widget.isContractor),
            const Divider(height: 24),
            Text('Lỗi khi nghiệm thu', style: Theme.of(context).textTheme.titleMedium),
          ],
          if (_items.isEmpty) const ListTile(title: Text('Chưa có lỗi nào được ghi.')),
          for (final it in _items)
            Card(
              child: ListTile(
                title: Text('#${it['seq']} ${it['note']}'),
                subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text([
                    punchStatusLabel[it['status']] ?? '${it['status']}',
                    if (it['location'] != null) it['location'],
                    if (it['fixNote'] != null) 'thợ: ${it['fixNote']}',
                    if ((it['reopenCount'] as num) > 0) 'mở lại ${it['reopenCount']} lần',
                  ].join(' · ')),
                  PhotoThumbs(photos: [?AttachedPhoto.maybe(it['photo']), ?AttachedPhoto.maybe(it['fixPhoto'])]),
                ]),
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
          if (widget.isContractor && st == 'acceptance') ...[
            if (_items.any((item) => item['status'] != 'closed'))
              const AppText('Cần đóng mọi lỗi trước khi bàn giao.', textColor: ColorName.gray55),
            OnBehalfButton(
              key: const Key('handover-on-behalf'),
              projectId: widget.projectId,
              title: 'Khách đã nhận bàn giao',
              subject: 'Bàn giao dự án ${p?['name'] ?? ''}',
              disabled: _items.any((item) => item['status'] != 'closed'),
              onConfirm: (input) async => _after(
                await _repo.project(widget.projectId, 'handover', onBehalf: input),
                'Đã xác nhận bàn giao', projectChanged: true,
              ),
            ),
          ],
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

