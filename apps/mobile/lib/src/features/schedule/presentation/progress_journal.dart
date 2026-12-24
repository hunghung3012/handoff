import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/photos/project_photos_repository.dart';
import '../../../core/result/result.dart';
import '../../estimates/presentation/work_labels.dart';
import '../../payments/data/payments_repository.dart';
import '../data/schedule_repository.dart';
import '../domain/schedule.dart';
import '../domain/schedule_geometry.dart';
import 'progress_photos.dart';

/// F1 [8]: cùng bộ soạn cho dự án chưa có lịch và trang ngày của lịch đã lưu.
class ProgressJournal extends StatefulWidget {
  const ProgressJournal({
    super.key,
    required this.projectId,
    required this.lines,
    required this.history,
    required this.pick,
    required this.camera,
    required this.editable,
    required this.canChangePercent,
    required this.onSaved,
    required this.repository,
    this.day,
    this.lateIndex,
    this.tasks = const [],
    this.onPartial,
  });
  final String projectId;
  final List<Json> lines, history;
  final PickPhotos pick;
  final PickPhotos? camera;
  final bool editable, canChangePercent;
  final VoidCallback onSaved;
  final VoidCallback? onPartial;
  final ScheduleRepository repository;
  final DateTime? day;
  final int? lateIndex;
  final List<ScheduleTask> tasks;
  @override
  State<ProgressJournal> createState() => _ProgressJournalState();
}

Map<Object, String> journalJobs(List<Json> lines, List<ScheduleTask> tasks) => {
  for (final line in lines)
    line['index'] as int:
        '${line['index'] + 1}. ${workTitle(line['room'], line['surface'], line['label'] ?? line['normName'])}',
  for (final task in tasks)
    if (task.kind != 'line') task.id!: task.name,
};

class _ProgressJournalState extends State<ProgressJournal> with CameraAttachment {
  final _repo = getIt<PaymentsRepository>();
  final _done = <String, bool>{};
  final _confirmed = <String, bool>{};
  final _deferred = <int>{};
  String? _error;
  bool get _hasLog =>
      _edit.isNotEmpty || _note.text.trim().isNotEmpty || _workers.text.isNotEmpty || _photos.ids.isNotEmpty;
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
    } else {
      _batch ??= _suggest(widget.lines);
    }
  }

  @override
  void initState() {
    super.initState();
    _workDate = widget.day;
    if (widget.editable) initCamera(widget.camera);
  }

  @override
  void didUpdateWidget(ProgressJournal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.editable && widget.editable) initCamera(widget.camera);
  }

  @override
  void dispose() {
    _note.dispose();
    _workers.dispose();
    _photos.dispose();
    super.dispose();
  }

  // Ngày hiện tại ở Việt Nam (UTC+7), kể cả khi thiết bị dùng múi giờ khác.
  DateTime get _today {
    final now = ScheduleGeometry.vietnamDay(DateTime.now());
    return DateTime(now.year, now.month, now.day);
  }

  Future<void> _chooseDate() async {
    final today = _today;
    final day = await showDatePicker(
      context: context,
      initialDate: _workDate ?? today,
      currentDate: today,
      firstDate: DateTime(1),
      lastDate: today,
      helpText: 'Ngày làm',
    );
    if (day != null && mounted) setState(() => _workDate = day);
  }

  /// F1 [2]: ưu tiên dòng vừa cập nhật hoặc việc đang làm, chưa có thì chọn ảnh chung.
  ProgressTag _suggest(List<Json> lines) {
    final active = lines.where((l) => (l['percent'] as num) > 0 && (l['percent'] as num) < 100);
    final working = widget.tasks.where((t) => t.status == 'doing').firstOrNull;
    final task = working ?? widget.tasks.where((t) => !t.done).firstOrNull;
    return (
      job:
          _edit.keys.lastOrNull ?? _done.keys.lastOrNull ?? task?.lineIndex ?? task?.id ?? active.firstOrNull?['index'],
      stage: 'during',
    );
  }

  Future<void> _editPhoto(int id, Map<Object, String> jobs, ProgressTag batch) async {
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
  Future<bool> _checkCompletion(List<Json> history, Map<Object, String> jobs, ProgressTag batch, {int? only}) async {
    for (final line in _edit.entries.where((e) => e.value == 100)) {
      if ((only != null && line.key != only) || _deferred.contains(line.key)) continue;
      final tag = (job: line.key, stage: 'after');
      final hasPhoto = history.any(
        (entry) => (entry['photos'] as List? ?? []).any(
          (photo) => photo['lineIndex'] == line.key && photo['stage'] == 'after',
        ),
      );
      if (hasPhoto || _tags(batch).containsValue(tag)) continue;
      final take = await askCompletionPhoto(context, jobs[line.key]!, hasCamera: cameraPicker != null);
      if (!mounted || take == null) return false;
      if (!take) {
        _deferred.add(line.key);
        continue;
      }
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

  /// F1 [8]: trên trang ngày, nhắc ngay khi thả thanh ở 100%, không nhắc lại nếu đã chọn Để sau.
  Future<void> _finishLine(int index) async {
    if (_edit[index] != 100 || _photos.busy || _saving) return;
    setState(() => _saving = true);
    try {
      await _checkCompletion(
        widget.history,
        journalJobs(widget.lines, widget.tasks),
        _batch ?? _suggest(widget.lines),
        only: index,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// F1 [8]: mỗi PATCH độc lập. Khi thử lại, bỏ qua việc đã lưu thành công.
  Future<void> _save(List<Json> history, Map<Object, String> jobs, ProgressTag batch) async {
    if (_saving || _photos.busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (!await _checkCompletion(history, jobs, batch) || !mounted) return;
      for (final e in _done.entries.toList()) {
        final result = await widget.repository.updateTask(e.key, {'done': e.value});
        if (!mounted) return;
        if (result case Err(:final error)) {
          _error = error.message;
          return;
        }
        _confirmed[e.key] = e.value;
        _done.remove(e.key);
        widget.onPartial?.call();
      }
      if (_hasLog) {
        final tags = _tags(batch);
        final r = await _repo.updateProgress(
          widget.projectId,
          Map.of(_edit),
          note: _note.text.trim().isEmpty ? null : _note.text.trim(),
          workers: int.tryParse(_workers.text),
          workDate: _workDate == null ? null : ScheduleGeometry.iso(_workDate!),
          photoIds: tags.keys.toList(),
          photoTags: [
            for (final e in tags.entries)
              {
                'photoId': e.key,
                if (e.value.job case final int index) 'lineIndex': index,
                if (e.value.job case final String id) 'taskId': id,
                'stage': e.value.stage,
              },
          ],
        );
        if (!mounted) return;
        if (r case Err(:final error)) {
          if (widget.day == null) {
            context.toast(error.message);
          } else {
            _error = error.message;
          }
          return;
        }
      }
      _edit.clear();
      _deferred.clear();
      _note.clear();
      _workers.clear();
      _workDate = widget.day;
      _custom.clear();
      _batch = null;
      _photos.dispose();
      _photos = _newPhotos();
      widget.onSaved();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.lines;
    final history = widget.history;
    final jobs = journalJobs(lines, widget.tasks);
    final byIndex = {for (final l in lines) l['index']: l};
    return AbsorbPointer(
      absorbing: _saving,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.day == null)
            for (final line in lines) _line(line, jobs[line['index']]!)
          else ...[
            if (widget.tasks.isEmpty) const AppText('Không có việc trong ngày này.', textAlign: TextAlign.left),
            for (final (i, task) in widget.tasks.indexed) ...[
              if (i == widget.lateIndex)
                const AppText(
                  'Việc đang chậm',
                  fontWeight: FontWeight.bold,
                  padding: EdgeInsets.symmetric(vertical: 10),
                  textAlign: TextAlign.left,
                ),
              if (task.kind == 'line' && byIndex.containsKey(task.lineIndex))
                _line(byIndex[task.lineIndex]!, task.name)
              else
                _extra(task),
            ],
          ],
          if (widget.editable) ...[
            const SizedBox(height: 8),
            if (widget.day == null) _dayFields() else _attendance(),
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
        ],
      ),
    );
  }

  Widget _extra(ScheduleTask t) {
    final id = t.id!;
    final original = _confirmed[id] ?? t.done;
    final done = _done[id] ?? original;
    if (!widget.editable || t.kind == 'line') {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: AppText(t.name, textAlign: TextAlign.left),
        trailing: AppText(done ? 'Xong' : 'Chưa xong'),
      );
    }
    return CheckboxListTile(
      key: Key('done-$id'),
      contentPadding: EdgeInsets.zero,
      title: AppText(t.name, textAlign: TextAlign.left),
      subtitle: const AppText('Xong', textAlign: TextAlign.left),
      value: done,
      onChanged: (value) => setState(() {
        _done.remove(id);
        if (value != null && value != original) _done[id] = value;
      }),
    );
  }

  Widget _attendance() {
    final n = int.tryParse(_workers.text) ?? 0;
    void change(int value) => setState(() => _workers.text = '$value');
    return Row(
      children: [
        const Expanded(child: AppText('Số thợ có mặt', textAlign: TextAlign.left)),
        IconButton(
          tooltip: 'Giảm số thợ',
          onPressed: n > 0 ? () => change(n - 1) : null,
          icon: const Icon(Icons.remove),
        ),
        SizedBox(
          width: 54,
          child: TextField(
            key: const Key('progress-workers'),
            controller: _workers,
            textAlign: TextAlign.center,
            decoration: const InputDecoration(hintText: '–', contentPadding: EdgeInsets.zero),
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
            onChanged: (_) => setState(() {}),
          ),
        ),
        IconButton(
          tooltip: 'Tăng số thợ',
          onPressed: n < 100 ? () => change(n + 1) : null,
          icon: const Icon(Icons.add),
        ),
      ],
    );
  }

  Widget _dayFields() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        flex: 3,
        child: InkWell(
          onTap: _chooseDate,
          borderRadius: BorderRadius.circular(12),
          child: InputDecorator(
            decoration: const InputDecoration(
              labelText: 'Ngày làm',
              prefixIcon: Icon(Icons.calendar_today_outlined, size: 18),
            ),
            child: AppText(
              (_workDate ?? _today).localized,
              maxLines: 1,
              enableAutoResize: true,
              textAlign: TextAlign.left,
            ),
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
    ],
  );

  bool get _tooManyWorkers => (int.tryParse(_workers.text) ?? 0) > 100;

  Widget _attachments(Map<Object, String> jobs, List<Json> history, ProgressTag batch) {
    final hasContent = _hasLog || _done.isNotEmpty;
    final failed = _photos.items.any((item) => item.status == UploadStatus.failed);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PhotoAttachField(
          controller: _photos,
          camera: cameraPicker,
          addLabel: 'Chọn ảnh',
          tileSize: 88,
          onPhotoTap: (id) => _editPhoto(id, jobs, batch),
          caption: (id) {
            final tag = _custom[id] ?? batch;
            return Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Column(
                children: [
                  AppText(stageLabels[tag.stage], fontSize: 12, fontWeight: FontWeight.w600),
                  AppText(
                    jobs[tag.job] ?? 'Ảnh chung',
                    fontSize: 11,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textColor: ColorName.gray55,
                  ),
                ],
              ),
            );
          },
        ),
        if (_photos.items.isNotEmpty) ...[
          const AppText(
            'Áp dụng cho cả lượt. Chạm vào ảnh để sửa riêng.',
            fontSize: 13,
            textColor: ColorName.gray55,
            padding: EdgeInsets.symmetric(vertical: 12),
            textAlign: TextAlign.left,
          ),
          ProgressTagFields(
            jobs: jobs,
            tag: batch,
            onChanged: (tag) => setState(() {
              _batch = tag;
              _custom.clear();
            }),
          ),
        ],
        const SizedBox(height: 14),
        if (_tooManyWorkers && widget.day != null) const AppText('Tối đa 100 thợ', textAlign: TextAlign.left),
        if (_error != null) AppText(_error, textColor: Theme.of(context).colorScheme.error, textAlign: TextAlign.left),
        AppButton(
          key: const Key('progress-save'),
          isButtonDisabled: !hasContent || _saving || _photos.busy || failed || _tooManyWorkers,
          isLoading: _saving,
          style: const AppButtonStyle(radius: 12),
          onPressed: () => _save(history, jobs, batch),
          title: _photos.busy
              ? 'Đang tải ảnh…'
              : failed
              ? 'Thử lại hoặc bỏ ảnh lỗi'
              : widget.day != null
              ? 'Lưu'
              : _edit.isEmpty
              ? 'Lưu nhật ký'
              : 'Lưu tiến độ (${_edit.length} thay đổi)',
        ),
      ],
    );
  }

  Widget _line(Json line, String title) {
    final i = line['index'] as int;
    final original = (line['percent'] as num).toDouble();
    final v = _edit[i] ?? original;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppText(
          '$title (${line['quantity']} ${unitLabel(line['unit'])}) — ${v.round()}%',
          height: 1.35,
          textAlign: TextAlign.left,
        ),
        if (widget.editable && widget.canChangePercent)
          Slider(
            value: v,
            max: 100,
            divisions: 20,
            label: '${v.round()}%',
            onChangeEnd: widget.day == null ? null : (_) => _finishLine(i),
            onChanged: (x) => setState(() {
              if (x != 100) _deferred.remove(i);
              _edit.remove(i);
              if (x != original) _edit[i] = x;
            }),
          )
        else
          LinearProgressIndicator(value: v / 100),
      ],
    );
  }
}
