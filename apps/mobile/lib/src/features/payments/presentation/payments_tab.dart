import 'package:flutter/material.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/photos/project_photos_repository.dart';
import '../../../core/result/result.dart';
import '../../estimates/presentation/estimates_tab.dart' show surfaceLabel;
import '../data/payments_repository.dart';

const milestoneStatusLabel = {
  'upcoming': 'Chưa tới mốc',
  'due': 'Đến hạn',
  'overdue': 'Quá hạn',
  'client_paid': 'Khách báo đã trả',
  'confirmed': 'Thợ đã nhận',
  'waived': 'Miễn (đã trừ hết do phát sinh giảm)',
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
  late final _loader = AsyncLoader<List<Json>>(
    () => _repo.milestones(widget.projectId),
    cacheKey: 'milestones:${widget.projectId}',
    cache: getIt<SwrCache>(),
    tasks: getIt<BackgroundTasks>(),
    label: 'Tải đợt thanh toán',
  );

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

  Future<void> _pay(Json m) async {
    final v = await showDialog<(List<String>, List<String>)>(
      context: context,
      builder: (_) => TextPhotoDialog(
        title: 'Báo đã trả: ${m['name']}',
        labels: const ['Ghi chú (ngân hàng, mã giao dịch…)'],
        photoLabel: 'Ảnh chuyển khoản',
        projectId: widget.projectId,
        kind: 'payment',
        okLabel: 'Đã chuyển',
      ),
    );
    if (v == null || !mounted) return;
    final note = v.$1[0];
    await _run(context, _repo.pay(m['id'] as String, note: note.isEmpty ? null : note, proofPhotoIds: v.$2), 'Đã báo thợ', _load);
  }

  @override
  Widget build(BuildContext context) => AsyncView(
        loader: _loader,
        skeleton: const SkeletonList.tiles(count: 4),
        isEmpty: (items) => items.isEmpty,
        empty: const EmptyState(icon: Icons.payments_outlined, message: 'Lịch thanh toán có sau khi khách duyệt báo giá.'),
        builder: (_, items) => ListView(padding: const EdgeInsets.all(12), children: [
          for (final m in items)
            Card(
              child: ListTile(
                leading: CircleAvatar(child: Text('${m['seq']}')),
                title: Text('${m['name']}${m['percent'] != null ? ' (${m['percent']}%)' : ''} · ${vnd(m['amountVnd'] as num)}'),
                subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text([
                    milestoneStatusLabel[m['status']] ?? '${m['status']}',
                    if (m['dueAt'] != null && const ['due', 'overdue'].contains(m['status'])) 'hạn ${_date(m['dueAt'])}',
                    if (m['paidNote'] != null) 'ghi chú: ${m['paidNote']}',
                    if (m['retention'] == true) 'giữ lại bảo hành, trả khi đóng dự án',
                    // F3: phát sinh giảm đã trừ vào đợt này (số gốc + từng lần trừ, do estimator tính).
                    if (m['originalAmountVnd'] != null)
                      'gốc ${vnd(m['originalAmountVnd'] as num)}, ${[
                        for (final a in (m['adjustments'] as List? ?? const []).cast<Map<String, dynamic>>())
                          'trừ phát sinh #${a['changeOrderSeq']} ${vnd((a['amountVnd'] as num).abs())}',
                      ].join(', ')}',
                  ].join(' · ')),
                  PhotoThumbs(photos: AttachedPhoto.listFrom(m['proofPhotos'])),
                ]),
                trailing: switch ((widget.isContractor, m['status'])) {
                  (false, 'due' || 'overdue') => FilledButton(onPressed: () => _pay(m), child: const Text('Đã trả')),
                  (true, 'client_paid') => FilledButton(
                      onPressed: () => _run(context, _repo.confirm(m['id'] as String), 'Đã xác nhận', _load),
                      child: const Text('Đã nhận')),
                  (_, 'confirmed') => const Icon(Icons.check_circle, color: Colors.green),
                  (_, 'waived') => const Icon(Icons.remove_circle_outline),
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
  /// Tiến độ; trước khi ký server trả 409 → không phải lỗi mà là "chưa có tiến độ" (hiện thông điệp của server).
  late final _loader = AsyncLoader<({Json? progress, String? notice})>(
    () async => switch (await _repo.progress(widget.projectId)) {
      Ok(:final value) => Ok((progress: value, notice: null)),
      Err(:final error) when error.status == 409 => Ok((progress: null, notice: error.message)),
      Err(:final error) => Err(error),
    },
    cacheKey: 'progress:${widget.projectId}',
    cache: getIt<SwrCache>(),
    tasks: getIt<BackgroundTasks>(),
    label: 'Tải tiến độ',
  );
  final Map<int, double> _edit = {};
  final _note = TextEditingController();

  /// F1: ảnh tiến độ, tải ngay lên Cloudinary (kind progress), gửi id khi lưu.
  late PhotoAttachController _photos = _newPhotos();

  PhotoAttachController _newPhotos() => PhotoAttachController(
        tasks: getIt<BackgroundTasks>(),
        label: 'Tải ảnh tiến độ',
        upload: (f, onProgress, cancel) => getIt<ProjectPhotosRepository>().upload(
          widget.projectId,
          kind: 'progress',
          bytes: f.bytes,
          filename: f.name,
          onProgress: onProgress,
          cancelToken: cancel,
        ),
      );

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _loader.dispose();
    _note.dispose();
    _photos.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    await _loader.load();
    if (mounted) setState(_edit.clear);
  }

  Future<void> _save() async {
    final r = await _repo.updateProgress(
      widget.projectId,
      Map.of(_edit),
      note: _note.text.trim().isEmpty ? null : _note.text.trim(),
      photoIds: _photos.ids,
    );
    if (!mounted) return;
    r.when(
      ok: (_) {
        _note.clear();
        _photos.dispose();
        _photos = _newPhotos();
        widget.onChanged?.call();
      },
      err: (e) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message))),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) => AsyncView(
        loader: _loader,
        skeleton: const SkeletonList.cards(count: 2, lines: 4),
        isEmpty: (d) => d.progress == null,
        empty: EmptyState(icon: Icons.timeline_outlined, message: _loader.data?.notice ?? 'Chưa có tiến độ.'),
        builder: (context, d) => _body(context, d.progress!),
      );

  Widget _body(BuildContext context, Json p) {
    return ListView(padding: const EdgeInsets.all(12), children: [
        ...[
          Text('Hoàn thành chung: ${p['overallPct']}%', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          LinearProgressIndicator(value: (double.tryParse(p['overallPct'] as String) ?? 0) / 100, minHeight: 8),
          const SizedBox(height: 12),
          for (final l in p['lines'] as List) _line(l as Json),
          if (widget.isContractor) ...[
            TextField(controller: _note, decoration: const InputDecoration(labelText: 'Ghi chú nhật ký (tuỳ chọn)')),
            const SizedBox(height: 8),
            PhotoAttachField(controller: _photos, addLabel: 'Ảnh tiến độ'),
            const SizedBox(height: 8),
            ListenableBuilder(
              listenable: _photos,
              builder: (_, _) => FilledButton(
                key: const Key('progress-save'),
                onPressed: _edit.isEmpty || _photos.busy ? null : _save,
                child: Text(_photos.busy ? 'Đang tải ảnh…' : 'Lưu tiến độ (${_edit.length} thay đổi)'),
              ),
            ),
          ],
          const Divider(height: 32),
          Text('Nhật ký', style: Theme.of(context).textTheme.titleMedium),
          for (final h in p['history'] as List)
            ListTile(
              dense: true,
              title: Text('${_date(h['createdAt'])}: chung ${h['overallPct']}%'),
              subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text([
                  for (final c in h['changes'] as List) 'hạng mục ${(c['index'] as int) + 1} → ${c['percent']}%',
                  if (h['note'] != null) h['note'],
                ].join(' · ')),
                PhotoThumbs(photos: AttachedPhoto.listFrom(h['photos'])),
              ]),
            ),
        ],
      ]);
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
