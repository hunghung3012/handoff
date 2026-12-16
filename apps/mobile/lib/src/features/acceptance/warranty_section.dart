import 'package:flutter/material.dart';

import '../../common/common.dart';
import '../../core/di/injector.dart';
import '../../core/network/api_client.dart';
import '../../core/photos/project_photos_repository.dart';
import '../../core/result/result.dart';

typedef Json = Map<String, dynamic>;

/// H3: yêu cầu bảo hành.
class WarrantyRepository {
  WarrantyRepository(this._api);
  final ApiClient _api;

  Future<Result<List<Json>>> list(String projectId) =>
      _api.get('/v1/projects/$projectId/warranty-claims', (j) => [for (final i in (j as Json)['items'] as List) i as Json]);

  Future<Result<Json>> create(String projectId, String note, {String? location, String? photoId}) => _api.post(
      '/v1/projects/$projectId/warranty-claims', {'note': note, 'location': ?location, 'photoId': ?photoId}, (j) => j as Json);

  /// accept {visitAt?, note?} | reject {reason} | resolve {note?, photoId?} (thợ); close | reopen (khách).
  Future<Result<Json>> act(String id, String action, [Json body = const {}]) =>
      _api.post('/v1/warranty-claims/$id/$action', body, (j) => j as Json);
}

const warrantyStatusLabel = {
  'open': 'Chờ thợ nhận',
  'accepted': 'Thợ đã nhận',
  'rejected': 'Thợ từ chối',
  'resolved': 'Thợ báo đã xử lý',
  'closed': 'Đã xong',
};

class WarrantySection extends StatefulWidget {
  const WarrantySection({
    super.key,
    required this.projectId,
    required this.isContractor,
    required this.canCreate,
    this.repo,
    this.tasks,
  });
  final String projectId;
  final bool isContractor;

  /// Khách báo được khi dự án đang bảo hành.
  final bool canCreate;
  final WarrantyRepository? repo;
  final BackgroundTasks? tasks;

  @override
  State<WarrantySection> createState() => _WarrantySectionState();
}

class _WarrantySectionState extends State<WarrantySection> {
  late final _repo = widget.repo ?? getIt<WarrantyRepository>();
  late final _loader = AsyncLoader<List<Json>>(() => _repo.list(widget.projectId), tasks: widget.tasks ?? getIt<BackgroundTasks>(), label: 'Tải bảo hành');

  @override
  void initState() {
    super.initState();
    _loader.load();
  }

  @override
  void dispose() {
    _loader.dispose();
    super.dispose();
  }

  Future<void> _after(Result<Json> r, String ok) async {
    if (!mounted) return;
    context.toast(r.when(ok: (_) => ok, err: (e) => e.message));
    await _loader.load();
  }

  Future<(List<String>, String?)?> _ask(String title, List<String> labels, String photoLabel) async {
    final v = await showDialog<(List<String>, List<String>)>(
      context: context,
      builder: (_) => TextPhotoDialog(
        title: title, labels: labels, photoLabel: photoLabel, projectId: widget.projectId, kind: 'handover', maxPhotos: 1,
      ),
    );
    return v == null ? null : (v.$1, v.$2.firstOrNull);
  }

  Future<void> _create() async {
    final v = await _ask('Báo bảo hành', ['Mô tả lỗi', 'Vị trí (tuỳ chọn)'], 'Ảnh lỗi');
    if (v == null || v.$1[0].isEmpty) return;
    final (t, photoId) = v;
    await _after(await _repo.create(widget.projectId, t[0], location: t[1].isEmpty ? null : t[1], photoId: photoId), 'Đã báo thợ');
  }

  Future<void> _accept(Json c) async {
    final now = DateTime.now();
    final day = await showDatePicker(context: context, firstDate: now, lastDate: now.add(const Duration(days: 90)), helpText: 'Ngày hẹn đến xử lý');
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 9, minute: 0));
    if (!mounted) return;
    final at = DateTime(day.year, day.month, day.day, time?.hour ?? 9, time?.minute ?? 0);
    await _after(await _repo.act(c['id'] as String, 'accept', {'visitAt': at.toUtc().toIso8601String()}), 'Đã hẹn khách');
  }

  Future<void> _reject(Json c) async {
    final ctl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Từ chối bảo hành'),
        content: TextField(controller: ctl, decoration: const InputDecoration(labelText: 'Lý do (bắt buộc)')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text.trim()), child: const Text('Từ chối')),
        ],
      ),
    );
    ctl.dispose();
    if (reason == null || reason.isEmpty) return;
    await _after(await _repo.act(c['id'] as String, 'reject', {'reason': reason}), 'Đã từ chối');
  }

  Future<void> _resolve(Json c) async {
    final v = await _ask('Đã xử lý: ${c['note']}', ['Ghi chú (tuỳ chọn)'], 'Ảnh sau xử lý');
    if (v == null) return;
    final (t, photoId) = v;
    await _after(await _repo.act(c['id'] as String, 'resolve', {if (t[0].isNotEmpty) 'note': t[0], 'photoId': ?photoId}), 'Đã báo khách');
  }

  String _local(String iso) {
    final d = DateTime.parse(iso).toLocal();
    String two(int x) => x.toString().padLeft(2, '0');
    return '${two(d.hour)}:${two(d.minute)} ${two(d.day)}/${two(d.month)}';
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Bảo hành', style: Theme.of(context).textTheme.titleMedium)),
          if (widget.canCreate && !widget.isContractor)
            FilledButton.tonalIcon(
              key: const Key('warranty-create'),
              onPressed: _create,
              icon: const Icon(Icons.build_circle_outlined),
              label: const Text('Báo bảo hành'),
            ),
        ]),
        // Nằm trong ListView của tab nghiệm thu: không dùng AsyncView (có vùng cuộn riêng).
        ValueListenableBuilder(
          valueListenable: _loader,
          builder: (_, st, _) => switch (st) {
            LoadState(data: final items?) when items.isEmpty => const ListTile(title: Text('Chưa có yêu cầu bảo hành.')),
            LoadState(data: final items?) => Column(children: [for (final c in items) _card(c)]),
            LoadState(error: final e?) => ErrorState(message: e.message, onRetry: _loader.load),
            _ => const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: LinearProgressIndicator()),
          },
        ),
      ]);

  Widget _card(Json c) {
    final st = c['status'] as String;
    final contractor = widget.isContractor;
    return Card(
      key: Key('warranty-${c['seq']}'),
      child: ListTile(
        title: Text('BH #${c['seq']} ${c['note']}'),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text([
            warrantyStatusLabel[st] ?? st,
            if (c['location'] != null) c['location'],
            if (c['visitAt'] != null && st == 'accepted') 'hẹn ${_local(c['visitAt'] as String)}',
            if (c['contractorNote'] != null) 'thợ: ${c['contractorNote']}',
            if (c['resolveNote'] != null) 'đã xử lý: ${c['resolveNote']}',
            if (c['rejectReason'] != null) 'lý do: ${c['rejectReason']}',
            if ((c['reopenCount'] as num? ?? 0) > 0) 'làm lại ${c['reopenCount']} lần',
          ].join(' · ')),
          PhotoThumbs(photos: [?AttachedPhoto.maybe(c['photo']), ?AttachedPhoto.maybe(c['resolvePhoto'])]),
        ]),
        trailing: switch ((contractor, st)) {
          (true, 'open') => Wrap(spacing: 4, children: [
              FilledButton(key: const Key('warranty-accept'), onPressed: () => _accept(c), child: const Text('Nhận, hẹn ngày')),
              TextButton(onPressed: () => _reject(c), child: const Text('Từ chối')),
            ]),
          (true, 'accepted') => FilledButton(onPressed: () => _resolve(c), child: const Text('Đã xử lý')),
          (false, 'resolved') => Wrap(spacing: 4, children: [
              FilledButton(
                  onPressed: () async => _after(await _repo.act(c['id'] as String, 'close'), 'Đã xác nhận'),
                  child: const Text('Đạt')),
              TextButton(
                  onPressed: () async => _after(await _repo.act(c['id'] as String, 'reopen'), 'Đã báo thợ làm lại'),
                  child: const Text('Chưa đạt')),
            ]),
          (_, 'closed') => const Icon(Icons.check_circle, color: Colors.green),
          _ => null,
        },
      ),
    );
  }
}
