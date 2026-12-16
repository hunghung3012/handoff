import 'package:flutter/material.dart';

import '../../common/common.dart';
import '../../core/di/injector.dart';
import '../../core/network/api_client.dart';
import '../../core/photos/project_photos_repository.dart';
import '../../core/result/result.dart';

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

  /// Hộp nhập chữ + 1 ảnh (tải ngay lên, kind handover). Trả (các ô chữ, id ảnh?).
  Future<(List<String>, String?)?> _askWithPhoto(String title, List<String> labels, String photoLabel) =>
      showDialog<(List<String>, String?)>(
        context: context,
        builder: (_) => PunchPhotoDialog(title: title, labels: labels, photoLabel: photoLabel, projectId: widget.projectId),
      );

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

/// H1: hộp ghi lỗi / báo đã sửa kèm 1 ảnh. Ảnh tải ngay lên dự án (kind handover); "OK" chờ ảnh tải xong.
class PunchPhotoDialog extends StatefulWidget {
  const PunchPhotoDialog({
    super.key,
    required this.title,
    required this.labels,
    required this.photoLabel,
    required this.projectId,
    this.photos,
  });
  final String title;
  final List<String> labels;
  final String photoLabel;
  final String projectId;

  /// Test truyền bộ điều khiển giả; mặc định tải qua ProjectPhotosRepository.
  final PhotoAttachController? photos;

  @override
  State<PunchPhotoDialog> createState() => _PunchPhotoDialogState();
}

class _PunchPhotoDialogState extends State<PunchPhotoDialog> {
  late final _fields = [for (final _ in widget.labels) TextEditingController()];
  late final _photos = widget.photos ??
      PhotoAttachController(
        max: 1,
        tasks: getIt<BackgroundTasks>(),
        label: 'Tải ${widget.photoLabel.toLowerCase()}',
        upload: (f, onProgress, cancel) => getIt<ProjectPhotosRepository>().upload(
          widget.projectId,
          kind: 'handover',
          bytes: f.bytes,
          filename: f.name,
          onProgress: onProgress,
          cancelToken: cancel,
        ),
      );

  @override
  void dispose() {
    for (final c in _fields) {
      c.dispose();
    }
    if (widget.photos == null) _photos.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (i, l) in widget.labels.indexed) TextField(controller: _fields[i], decoration: InputDecoration(labelText: l)),
          const SizedBox(height: 12),
          PhotoAttachField(controller: _photos, addLabel: widget.photoLabel),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
          ListenableBuilder(
            listenable: _photos,
            builder: (_, _) => FilledButton(
              key: const Key('punch-ok'),
              onPressed: _photos.busy
                  ? null
                  : () => Navigator.pop(context, ([for (final c in _fields) c.text.trim()], _photos.ids.firstOrNull)),
              child: Text(_photos.busy ? 'Đang tải ảnh…' : 'OK'),
            ),
          ),
        ],
      );
}
