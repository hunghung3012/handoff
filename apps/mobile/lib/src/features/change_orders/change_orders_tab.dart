import 'package:flutter/material.dart';

import '../../common/common.dart';
import '../../core/di/injector.dart';
import '../../core/network/api_client.dart';
import '../../core/i18n/labels.dart';
import '../../core/result/result.dart';
import '../../core/photos/project_photos_repository.dart';
import '../estimates/data/estimates_repository.dart';
import '../estimates/presentation/estimates_tab.dart' show surfaceLabel;
import '../rooms/data/rooms_repository.dart';
import '../rooms/domain/room.dart';

class ChangeOrdersRepository {
  ChangeOrdersRepository(this._api);
  final ApiClient _api;

  Future<Result<List<Json>>> list(String projectId) =>
      _api.get('/v1/projects/$projectId/change-orders', (j) => [for (final c in j['items'] as List) c as Json]);

  /// [photoIds]: ảnh hiện trạng đã tải (kind survey).
  Future<Result<Json>> create(String projectId, String reason, List<Json> lines, {List<String> photoIds = const []}) => _api.post(
      '/v1/projects/$projectId/change-orders',
      {'reason': reason, 'lines': lines, if (photoIds.isNotEmpty) 'photoIds': photoIds},
      (j) => j as Json);

  /// send | cancel (thợ), approve | reject (khách)
  Future<Result<Json>> act(String id, String action, {String? note}) =>
      _api.post('/v1/change-orders/$id/$action', {'note': ?note}, (j) => j as Json);
}

const coStatusLabel = {
  'draft': 'Nháp',
  'sent': 'Chờ khách duyệt',
  'approved': 'Đã duyệt',
  'rejected': 'Khách từ chối',
  'cancelled': 'Đã huỷ',
};

/// F3: phát sinh sau ký. Thợ lập (thêm/bớt + lý do), estimator tính chênh, khách duyệt.
class ChangeOrdersTab extends StatefulWidget {
  const ChangeOrdersTab({super.key, required this.projectId, required this.isContractor, this.canCreate = false, this.onChanged});
  final String projectId;
  final bool isContractor;
  final bool canCreate;
  final VoidCallback? onChanged;
  @override
  State<ChangeOrdersTab> createState() => _ChangeOrdersTabState();
}

class _ChangeOrdersTabState extends State<ChangeOrdersTab> {
  final _repo = getIt<ChangeOrdersRepository>();
  late final _loader = AsyncLoader<List<Json>>(
    () => _repo.list(widget.projectId),
    cacheKey: 'change-orders:${widget.projectId}',
    cache: getIt<SwrCache>(),
    tasks: getIt<BackgroundTasks>(),
    label: 'Tải phát sinh',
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

  Future<void> _act(Json c, String action, String ok) async {
    final r = await _repo.act(c['id'] as String, action);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.when(ok: (_) => ok, err: (e) => e.message))));
    if (action == 'approve') widget.onChanged?.call();
    await _load();
  }

  Future<void> _create() async {
    final rooms = (await getIt<RoomsRepository>().list(widget.projectId)).when(ok: (v) => v, err: (_) => <Room>[]);
    final works = (await getIt<EstimatesRepository>().catalog(widget.projectId))
        .when(ok: (v) => [for (final w in v['items'] as List) w as Json], err: (_) => <Json>[]);
    if (!mounted || works.isEmpty) return;
    final res = await showDialog<(String, List<Json>, List<String>)>(
      context: context,
      builder: (_) => _CreateDialog(rooms: rooms, works: works, projectId: widget.projectId),
    );
    if (res == null) return;
    final r = await _repo.create(widget.projectId, res.$1, res.$2, photoIds: res.$3);
    if (!mounted) return;
    r.when(ok: (_) {}, err: (e) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message))));
    await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: AsyncView(
          loader: _loader,
          skeleton: const SkeletonList.cards(count: 2, lines: 3),
          isEmpty: (items) => items.isEmpty,
          empty: const EmptyState(icon: Icons.add_road_outlined, message: 'Chưa có phát sinh.'),
          builder: (_, _) => ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 80), children: [
            for (final c in _items) _card(c),
          ]),
        ),
        floatingActionButton: widget.canCreate
            ? FloatingActionButton.extended(heroTag: 'fab-change-orders', onPressed: _create, icon: const Icon(Icons.add), label: const Text('Lập phát sinh'))
            : null,
      );

  Widget _card(Json c) {
    final st = c['status'] as String;
    final d = c['deltaVnd'] as num;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Phát sinh #${c['seq']} · ${coStatusLabel[st] ?? st}', style: Theme.of(context).textTheme.titleMedium),
          Text('Lý do: ${c['reason']}'),
          for (final l in c['lines'] as List)
            Text('${l['changeType'] == 'add' ? '+ Thêm' : '− Bớt'} ${l['room']} · ${surfaceLabel[l['surface']]} · ${l['work']}: ${l['quantity']} m²'),
          Text('Chênh lệch: ${d >= 0 ? '+' : ''}${vnd(d)}',
              style: TextStyle(fontWeight: FontWeight.bold, color: d >= 0 ? Colors.red.shade700 : Colors.green.shade700)),
          if (c['clientNote'] != null) Text('Khách ghi: ${c['clientNote']}'),
          PhotoThumbs(photos: AttachedPhoto.listFrom(c['photos'])),
          if (c['deduction'] case final Map<String, dynamic> dd) ...[
            Text('Đã trừ ${vnd(dd['appliedVnd'] as num)} vào ${[
              for (final m in (dd['milestones'] as List).cast<Map<String, dynamic>>()) 'đợt ${m['seq']}',
            ].join(', ')}'),
            if ((dd['refundVnd'] as num) > 0)
              Text('Thợ hoàn cho khách ${vnd(dd['refundVnd'] as num)} (các đợt chưa trả không đủ để trừ)',
                  style: TextStyle(color: Colors.orange.shade800)),
          ],
          Wrap(spacing: 8, children: [
            if (widget.isContractor && st == 'draft') FilledButton(onPressed: () => _act(c, 'send', 'Đã gửi khách'), child: const Text('Gửi khách')),
            if (widget.isContractor && const ['draft', 'sent'].contains(st))
              TextButton(onPressed: () => _act(c, 'cancel', 'Đã huỷ'), child: const Text('Huỷ')),
            if (!widget.isContractor && st == 'sent') ...[
              FilledButton(onPressed: () => _act(c, 'approve', 'Đã duyệt'), child: const Text('Duyệt')),
              TextButton(onPressed: () => _act(c, 'reject', 'Đã từ chối'), child: const Text('Từ chối')),
            ],
          ]),
        ]),
      ),
    );
  }
}

class _CreateDialog extends StatefulWidget {
  const _CreateDialog({required this.rooms, required this.works, required this.projectId});
  final String projectId;
  final List<Room> rooms;
  final List<Json> works;
  @override
  State<_CreateDialog> createState() => _CreateDialogState();
}

class _CreateDialogState extends State<_CreateDialog> {
  final _reason = TextEditingController();
  final _lines = <Json>[];
  String _type = 'add';
  Room? _room;
  late Json _work = widget.works.first;
  final _qty = TextEditingController();

  /// Ảnh hiện trạng (kind survey), tải ngay lên dự án.
  late final _photos = PhotoAttachController(
    tasks: getIt<BackgroundTasks>(),
    label: 'Tải ảnh hiện trạng',
    upload: (f, onProgress, cancel) => getIt<ProjectPhotosRepository>().upload(
      widget.projectId,
      kind: 'survey',
      bytes: f.bytes,
      filename: f.name,
      onProgress: onProgress,
      cancelToken: cancel,
    ),
  );

  @override
  void dispose() {
    _photos.dispose();
    _reason.dispose();
    _qty.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Lập phát sinh'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(controller: _reason, decoration: const InputDecoration(labelText: 'Lý do (bắt buộc)')),
            for (final (i, l) in _lines.indexed)
              ListTile(
                dense: true,
                title: Text('${l['changeType'] == 'add' ? '+' : '−'} ${l['roomName'] ?? 'Chung'} · ${surfaceLabel[l['surface']]} ${l['work']}: ${l['quantity']}'),
                trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _lines.removeAt(i))),
              ),
            const Divider(),
            SegmentedButton<String>(
              segments: const [ButtonSegment(value: 'add', label: Text('Thêm')), ButtonSegment(value: 'remove', label: Text('Bớt'))],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
            DropdownButton<Room?>(
              value: _room,
              isExpanded: true,
              hint: const Text('${L.area} (tuỳ chọn)'),
              items: [
                const DropdownMenuItem(value: null, child: Text('Chung')),
                for (final r in widget.rooms) DropdownMenuItem(value: r, child: Text(r.name)),
              ],
              onChanged: (r) => setState(() => _room = r),
            ),
            DropdownButton<Json>(
              value: _work,
              isExpanded: true,
              items: [
                for (final w in widget.works)
                  DropdownMenuItem(value: w, child: Text('${surfaceLabel[w['surface']]}: ${w['normName']}', overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (w) => setState(() => _work = w ?? _work),
            ),
            TextField(controller: _qty, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Khối lượng (m²)')),
            TextButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Thêm dòng'),
              onPressed: () {
                if (_qty.text.trim().isEmpty) return;
                setState(() {
                  _lines.add({
                    'changeType': _type,
                    'roomId': ?_room?.id,
                    'roomName': ?_room?.name,
                    'surface': _work['surface'],
                    'work': _work['work'],
                    'quantity': _qty.text.trim().replaceAll(',', '.'),
                  });
                  _qty.clear();
                });
              },
            ),
            const SizedBox(height: 8),
            PhotoAttachField(controller: _photos, addLabel: 'Ảnh hiện trạng'),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
          ListenableBuilder(
            listenable: _photos,
            builder: (_, _) => FilledButton(
              onPressed: _lines.isEmpty || _reason.text.trim().isEmpty || _photos.busy
                  ? null
                  : () => Navigator.pop(context, (
                        _reason.text.trim(),
                        [for (final l in _lines) {...l}..remove('roomName')],
                        _photos.ids,
                      )),
              child: Text(_photos.busy ? 'Đang tải ảnh…' : 'Tính + lưu nháp'),
            ),
          ),
        ],
      );
}
