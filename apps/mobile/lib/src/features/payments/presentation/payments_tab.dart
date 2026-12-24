import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../common/common.dart';
import '../../../common/widgets/on_behalf_dialog.dart';
import '../../../core/di/injector.dart';
import '../../../core/photos/project_photos_repository.dart';
import '../../../core/result/result.dart';
import '../../estimates/presentation/work_labels.dart';
import '../data/payments_repository.dart';
import 'progress_photos.dart';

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
                  if (m['onBehalf'] case final Json evidence) OnBehalfLabel(evidence),
                  // F1 [4]: phát sinh G4 đã theo dõi tiền riêng ở thẻ thanh toán.
                  if (widget.isContractor && m['hasTransferRequest'] == true &&
                      const ['due', 'overdue'].contains(m['status']))
                    const AppText(
                      'Vào tab Phát sinh để ghi tiền ở thẻ thanh toán phát sinh.',
                      textColor: ColorName.gray55, textAlign: TextAlign.left,
                    )
                  else if (widget.isContractor && const ['due', 'overdue'].contains(m['status']))
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: OnBehalfButton(
                        key: Key('pay-on-behalf-${m['id']}'),
                        projectId: widget.projectId,
                        title: 'Đã nhận tiền',
                        subject: '${m['name']} · ${vnd(m['amountVnd'] as num)}',
                        payment: true,
                        onConfirm: (input) => _run(
                          context, _repo.pay(m['id'] as String, onBehalf: input), 'Đã ghi nhận tiền', _load,
                        ),
                      ),
                    ),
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

/// F1 [2]: thợ có thể chỉ ghi nhật ký, % chung luôn lấy từ gateway.
class ProgressTab extends StatefulWidget {
  const ProgressTab({
    super.key, required this.projectId, required this.isContractor, this.onChanged,
    this.pick = pickWithImagePicker, this.camera,
  });
  final String projectId;
  final bool isContractor;
  final VoidCallback? onChanged;
  final PickPhotos pick;
  final PickPhotos? camera;
  @override
  State<ProgressTab> createState() => _ProgressTabState();
}

class _ProgressTabState extends State<ProgressTab> with CameraAttachment {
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
  final _workers = TextEditingController();
  DateTime? _workDate;
  bool _saving = false;
  ProgressTag? _batch;
  final _custom = <int, ProgressTag>{};

  /// F1: ảnh tiến độ, tải ngay lên Cloudinary (kind progress), gửi id khi lưu.
  late PhotoAttachController _photos = _newPhotos();

  PhotoAttachController _newPhotos() => PhotoAttachController(
        tasks: getIt<BackgroundTasks>(),
        pick: widget.pick,
        label: 'Tải ảnh tiến độ',
        upload: (f, onProgress, cancel) => getIt<ProjectPhotosRepository>().upload(
          widget.projectId,
          kind: 'progress',
          bytes: f.bytes,
          filename: f.name,
          onProgress: onProgress,
          cancelToken: cancel,
        ),
      )..addListener(_syncBatch);

  /// F1 [2]: giữ việc đã gợi ý cho ảnh khi thợ kéo tiếp thanh % của việc khác.
  void _syncBatch() {
    if (_photos.items.isEmpty) {
      _batch = null;
      _custom.clear();
    } else if (_batch == null) {
      final lines = _loader.data?.progress?['lines'] as List?;
      if (lines != null) _batch = _suggest(lines.cast<Json>());
    }
  }

  @override
  void initState() {
    super.initState();
    _loader.load();
    if (widget.isContractor) initCamera(widget.camera);
  }

  @override
  void dispose() {
    _loader.dispose();
    _note.dispose();
    _workers.dispose();
    _photos.dispose();
    super.dispose();
  }

  // Ngày hiện tại ở Việt Nam (UTC+7), kể cả khi thiết bị dùng múi giờ khác.
  DateTime get _today {
    final now = DateTime.now().toUtc().add(const Duration(hours: 7));
    return DateTime(now.year, now.month, now.day);
  }

  Future<void> _chooseDate() async {
    final today = _today;
    final day = await showDatePicker(
      context: context, initialDate: _workDate ?? today, currentDate: today,
      firstDate: DateTime(1), lastDate: today, helpText: 'Ngày làm',
    );
    if (day != null && mounted) setState(() => _workDate = day);
  }

  /// F1 [2]: ưu tiên dòng vừa cập nhật hoặc việc đang làm, chưa có thì chọn ảnh chung.
  ProgressTag _suggest(List<Json> lines) {
    final active = lines.where((l) => (l['percent'] as num) > 0 && (l['percent'] as num) < 100);
    return (lineIndex: _edit.keys.lastOrNull ?? active.firstOrNull?['index'] as int?, stage: 'during');
  }

  Future<void> _editPhoto(int id, Map<int, String> jobs, ProgressTag batch) async {
    final file = _photos.items.firstWhere((item) => item.id == id).file;
    final tag = await editProgressPhoto(context, file, jobs, _custom[id] ?? batch);
    if (tag != null && mounted) setState(() => _custom[id] = tag);
  }

  /// F1 [2]: Cloudinary có thể trả cùng id khi chọn lại một ảnh. Mỗi id gửi một nhãn.
  Map<String, ProgressTag> _tags(ProgressTag batch) => {
    for (final item in _photos.items)
      if (item.result case final photo?) photo.id: _custom[item.id] ?? batch,
  };

  /// F1 [2]: kiểm tra cả ảnh đã lưu lẫn ảnh mới của từng việc đạt 100%.
  Future<bool> _checkCompletion(List<Json> history, Map<int, String> jobs, ProgressTag batch) async {
    for (final line in _edit.entries.where((e) => e.value == 100)) {
      final tag = (lineIndex: line.key, stage: 'after');
      final hasPhoto = history.any((entry) => (entry['photos'] as List? ?? []).any(
        (photo) => photo['lineIndex'] == line.key && photo['stage'] == 'after',
      ));
      if (hasPhoto || _tags(batch).containsValue(tag)) continue;
      final take = await askCompletionPhoto(context, jobs[line.key]!, hasCamera: cameraPicker != null);
      if (!mounted || take == null) return false;
      if (!take) continue;
      if (_photos.full) {
        context.toast('Đã đủ 10 ảnh. Hãy bỏ bớt hoặc đổi nhãn một ảnh thành Xong.');
        return false;
      }
      final id = await _photos.pickForAttachment(context, camera: cameraPicker, single: true);
      if (!mounted || id == null) return false;
      _custom[id] = tag;
      if (_photos.items.any((item) => item.status != UploadStatus.done)) return false;
    }
    return true;
  }

  /// F1 [2]: chỉ xoá nội dung đang soạn sau khi gateway xác nhận.
  Future<void> _save(List<Json> history, Map<int, String> jobs, ProgressTag batch) async {
    if (_saving || _photos.busy) return;
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      if (!await _checkCompletion(history, jobs, batch) || !mounted) return;
      final tags = _tags(batch);
      final r = await _repo.updateProgress(
        widget.projectId,
        Map.of(_edit),
        note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        workers: int.tryParse(_workers.text),
        workDate: _workDate?.toIso8601String().substring(0, 10),
        photoIds: tags.keys.toList(),
        photoTags: [
          for (final e in tags.entries)
            {'photoId': e.key, 'lineIndex': ?e.value.lineIndex, 'stage': e.value.stage},
        ],
      );
      if (!mounted) return;
      if (r case Err(:final error)) {
        context.toast(error.message);
        return;
      }
      _edit.clear();
      _note.clear();
      _workers.clear();
      _workDate = null;
      _custom.clear();
      _batch = null;
      _photos.dispose();
      _photos = _newPhotos();
      widget.onChanged?.call();
      await _loader.load();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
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
    final lines = (p['lines'] as List).cast<Json>();
    final history = (p['history'] as List).cast<Json>();
    final jobs = {
      for (final line in lines)
        line['index'] as int: '${line['index'] + 1}. ${workTitle(line['room'], line['surface'], line['label'] ?? line['normName'])}',
    };
    return AbsorbPointer(
      absorbing: _saving,
      child: ListView(padding: const EdgeInsets.all(12), children: [
        AppText('Hoàn thành chung: ${p['overallPct']}%', fontSize: 20, fontWeight: FontWeight.w700),
        const SizedBox(height: 6),
        LinearProgressIndicator(value: (double.tryParse(p['overallPct'] as String) ?? 0) / 100, minHeight: 8),
        const SizedBox(height: 12),
        for (final line in lines) _line(line, jobs[line['index']]!),
        if (widget.isContractor) ...[
          const SizedBox(height: 8),
          _dayFields(),
          const SizedBox(height: 10),
          TextField(
            controller: _note,
            onChanged: (_) => setState(() {}),
            maxLines: 2,
            minLines: 1,
            inputFormatters: [LengthLimitingTextInputFormatter(1000)],
            decoration: const InputDecoration(labelText: 'Ghi chú nhật ký (tuỳ chọn)'),
          ),
          const SizedBox(height: 12),
          ListenableBuilder(
            listenable: _photos,
            builder: (_, _) => _attachments(jobs, history, _batch ?? _suggest(lines)),
          ),
        ],
        const Divider(height: 32),
        const AppText('Nhật ký', fontSize: 18, fontWeight: FontWeight.w700),
        const SizedBox(height: 8),
        for (final entry in history) ProgressHistoryEntry(entry: entry, jobs: jobs),
      ]),
    );
  }

  Widget _dayFields() => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Expanded(
      flex: 3,
      child: InkWell(
        onTap: _chooseDate,
        borderRadius: BorderRadius.circular(12),
        child: InputDecorator(
          decoration: const InputDecoration(labelText: 'Ngày làm', prefixIcon: Icon(Icons.calendar_today_outlined, size: 18)),
          child: AppText((_workDate ?? _today).localized, maxLines: 1, enableAutoResize: true),
        ),
      ),
    ),
    const SizedBox(width: 10),
    Expanded(
      flex: 2,
      child: TextField(
        key: const Key('progress-workers'),
        controller: _workers,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: 'Số thợ',
          hintText: '0 – 100',
          errorText: _tooManyWorkers ? 'Tối đa 100' : null,
        ),
      ),
    ),
  ]);

  bool get _tooManyWorkers => (int.tryParse(_workers.text) ?? 0) > 100;

  Widget _attachments(Map<int, String> jobs, List<Json> history, ProgressTag batch) {
    final hasContent = _edit.isNotEmpty || _note.text.trim().isNotEmpty || _workers.text.isNotEmpty || _photos.ids.isNotEmpty;
    final failed = _photos.items.any((item) => item.status == UploadStatus.failed);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PhotoAttachField(
        controller: _photos,
        camera: cameraPicker,
        addLabel: 'Chọn ảnh',
        tileSize: 88,
        onPhotoTap: (id) => _editPhoto(id, jobs, batch),
        caption: (id) {
          final tag = _custom[id] ?? batch;
          return AppText(
            '${tag.lineIndex == null ? 'Chung' : '#${tag.lineIndex! + 1}'} · ${stageLabels[tag.stage]}',
            fontSize: 12, fontWeight: FontWeight.w600, maxLines: 1, enableAutoResize: true,
            textAlign: TextAlign.center, padding: const EdgeInsets.only(top: 5),
          );
        },
      ),
      if (_photos.items.isNotEmpty) ...[
        const AppText('Áp dụng cho cả lượt. Chạm vào ảnh để sửa riêng.',
          fontSize: 13, textColor: ColorName.gray55, padding: EdgeInsets.symmetric(vertical: 12)),
        ProgressTagFields(
          jobs: jobs, tag: batch,
          onChanged: (tag) => setState(() {
            _batch = tag;
            _custom.clear();
          }),
        ),
      ],
      const SizedBox(height: 14),
      AppButton(
        key: const Key('progress-save'),
        isButtonDisabled: !hasContent || _saving || _photos.busy || failed || _tooManyWorkers,
        isLoading: _saving,
        style: const AppButtonStyle(radius: 12),
        onPressed: () => _save(history, jobs, batch),
        title: _photos.busy ? 'Đang tải ảnh…' : failed ? 'Thử lại hoặc bỏ ảnh lỗi'
            : _edit.isEmpty ? 'Lưu nhật ký' : 'Lưu tiến độ (${_edit.length} thay đổi)',
      ),
    ]);
  }

  Widget _line(Json line, String title) {
    final i = line['index'] as int;
    final original = (line['percent'] as num).toDouble();
    final v = _edit[i] ?? original;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      AppText('$title (${line['quantity']} ${unitLabel(line['unit'])}) — ${v.round()}%', height: 1.35),
      if (widget.isContractor)
        Slider(
          value: v, max: 100, divisions: 20, label: '${v.round()}%',
          onChanged: (x) => setState(() {
            _edit.remove(i);
            if (x != original) _edit[i] = x;
          }),
        )
      else
        LinearProgressIndicator(value: v / 100),
    ]);
  }
}
