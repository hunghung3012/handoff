import 'package:flutter/material.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/network/api_client.dart';
import '../../../core/result/result.dart';
import '../../change_orders/change_orders_repository.dart' show ChangeOrdersRepository;
import '../../payments/data/payments_repository.dart';
import '../../quotes/data/quotes_repository.dart' show QuotesRepository;
import '../data/schedule_repository.dart';
import '../domain/schedule.dart';
import '../domain/schedule_geometry.dart';
import 'create_schedule_screen.dart';
import 'schedule_forms.dart';
import 'progress_journal.dart';
import 'progress_photos.dart';
import 'schedule_chart.dart';
import 'task_sheet.dart';

/// F1 [8]: giữ riêng lỗi lịch để tiến độ và nhật ký vẫn dùng được.
class _Progress {
  _Progress({this.progress, this.schedule, this.notice, this.error, this.sequences = const {}});
  final Json? progress;
  ProjectSchedule? schedule;
  final String? notice, error;
  final Map<String, int> sequences;
}

/// F1 [8]: lịch đã lưu ở trên tiến độ chung. Chưa có lịch vẫn soạn nhật ký như trước.
class ProgressTab extends StatefulWidget {
  const ProgressTab({
    super.key,
    required this.projectId,
    required this.isContractor,
    this.onChanged,
    this.canEdit = true,
    this.canChangePercent = true,
    this.pick = pickWithImagePicker,
    this.camera,
  });
  final String projectId;
  final bool isContractor, canEdit, canChangePercent;
  final VoidCallback? onChanged;
  final PickPhotos pick;
  final PickPhotos? camera;

  @override
  State<ProgressTab> createState() => _ProgressTabState();
}

class _ProgressTabState extends State<ProgressTab> {
  bool _saving = false;
  final _repo = getIt<PaymentsRepository>();
  final _schedule = ScheduleRepository(getIt<ApiClient>());
  bool get editable => widget.isContractor && widget.canEdit;
  late final _loader = AsyncLoader<_Progress>(
    _fetch,
    cacheKey: 'progress:${widget.projectId}',
    cache: getIt<SwrCache>(),
    tasks: getIt<BackgroundTasks>(),
    label: 'Tải tiến độ',
  );

  Future<Result<_Progress>> _fetch() async {
    final id = widget.projectId;
    final result = await _repo.progress(id);
    if (result case Err(:final error)) {
      if (error.status == 409) return Ok(_Progress(notice: error.message));
      return Err(error);
    }
    final progress = (result as Ok<Json>).value;
    final view = await _schedule.get(id);
    if (view case Err(:final error)) return Ok(_Progress(progress: progress, error: error.message));
    final schedule = (view as Ok<ProjectSchedule?>).value;
    final sequences = <String, int>{};
    String? warning;
    if (schedule != null && schedule.tasks.any((t) => t.changeOrderId != null)) {
      final orders = await getIt<ChangeOrdersRepository>().list(id);
      switch (orders) {
        case Ok(:final value):
          for (final order in value) {
            sequences[order['id']] = order['seq'];
          }
        case Err(:final error):
          warning = 'Không tải được số phát sinh. ${error.message}';
      }
    }
    return Ok(_Progress(progress: progress, schedule: schedule, sequences: sequences, error: warning));
  }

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

  void _changed() {
    if (!mounted) return;
    _loader.load();
    widget.onChanged?.call();
  }

  /// F1 [9]: tra báo giá đã duyệt khi thợ mở màn tạo lịch.
  Future<void> _create(List<Json> lines, List<Json> history) async {
    if (_saving) return;
    setState(() => _saving = true);
    final result = await QuotesRepository(getIt<ApiClient>()).list(widget.projectId);
    if (!mounted) return;
    setState(() => _saving = false);
    if (result case Err(:final error)) {
      context.toast(error.message);
      return;
    }
    final quote = (result as Ok<List<Json>>).value.where((q) => q['status'] == 'approved').firstOrNull;
    if (quote == null) {
      context.toast('Chưa có báo giá đã duyệt.');
      return;
    }
    final refresh = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => CreateScheduleScreen(
          projectId: widget.projectId,
          repository: _schedule,
          quote: quote,
          lines: lines,
          history: history,
        ),
      ),
    );
    if (mounted && refresh == true) await _loader.load();
  }

  /// F1 [9]: chỉ thay bản đã lưu bằng phản hồi gateway, không ghi vị trí tạm vào cache.
  Future<void> _write(_Progress data, Future<Result<ProjectSchedule?>> Function() send, {bool reload = false}) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final response = await send();
      if (!mounted) return;
      switch (response) {
        case Err(:final error):
          context.toast(error.message);
          if (error.status == 409 || reload) await _loader.load();
        case Ok(:final value):
          if (data != _loader.data || value == null || reload) {
            await _loader.load();
          } else {
            for (final order in data.schedule!.unscheduledChangeOrders) {
              data.sequences[order['id']] = order['seq'];
            }
            data.schedule = value;
          }
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _add(_Progress data, [Json? order]) async {
    final schedule = data.schedule!;
    final input = await TaskForm(
      workers: schedule.workers,
      sunday: schedule.workSunday,
      changeOrder: order,
    ).show(context);
    if (!mounted || input == null) return;
    await _write(
      data,
      () => _schedule.addTask(widget.projectId, {
        'start': ScheduleGeometry.iso(input.first),
        'end': ScheduleGeometry.iso(input.last),
        'workers': input.workers,
        if (order == null) ...{
          'kind': 'free',
          'name': input.name,
          'dayKind': input.dayKind,
        } else ...{
          'kind': 'change_order',
          'changeOrderId': order['id'],
        },
      }),
    );
  }

  Future<void> _delete(_Progress data, ScheduleTask task) async {
    final ok = await confirmSchedule(
      context,
      'Xoá việc tự thêm?',
      'Xoá',
      content: '${task.name}. Ảnh đã lưu sẽ trở thành ảnh chung.',
    );
    if (!mounted || !ok) return;
    await _write(data, () => _schedule.deleteTask(widget.projectId, task.id!), reload: true);
  }

  Widget _actions(_Progress data) {
    final schedule = data.schedule!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (schedule.tasks.length < 200 && schedule.tasks.where((t) => t.kind == 'free').length < 50)
          TextButton.icon(
            key: const Key('add-free'),
            onPressed: () => _add(data),
            icon: const Icon(Icons.add),
            label: const Text('Thêm việc'),
          ),
        for (final order in schedule.unscheduledChangeOrders)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppText(
                    'Phát sinh #${order['seq']} chưa có ngày làm',
                    fontWeight: FontWeight.w600,
                    textAlign: TextAlign.left,
                  ),
                  AppText(order['title'] ?? order['reason'], textAlign: TextAlign.left),
                  const SizedBox(height: 10),
                  AppButton(
                    key: Key('add-order-${order['id']}'),
                    title: 'Thêm vào lịch',
                    height: 40,
                    buttonType: ButtonType.outline,
                    isButtonDisabled: schedule.tasks.length >= 200,
                    onPressed: () => _add(data, order),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => AsyncView(
    loader: _loader,
    skeleton: const SkeletonList.cards(count: 2, lines: 4),
    builder: (context, data) {
      final p = data.progress;
      if (p == null) {
        return ListView(
          children: [EmptyState(icon: Icons.timeline_outlined, message: data.notice ?? 'Chưa có tiến độ.')],
        );
      }
      final lines = (p['lines'] as List).cast<Json>();
      final history = (p['history'] as List).cast<Json>();
      final schedule = data.schedule;
      final jobs = journalJobs(lines, schedule?.tasks ?? []);
      final today = ScheduleGeometry.vietnamDay(DateTime.now());
      return AbsorbPointer(
        absorbing: _saving,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (data.error != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      children: [
                        AppText(
                          schedule == null ? 'Không tải được lịch. ${data.error}' : data.error,
                          textAlign: TextAlign.left,
                        ),
                        TextButton(onPressed: _loader.load, child: const Text('Thử lại')),
                      ],
                    ),
                  ),
                ),
              if (schedule != null) ...[
                ScheduleChart(
                  tasks: schedule.tasks,
                  workSunday: schedule.workSunday,
                  onEdit: editable
                      ? (edit) => _write(data, () => _schedule.updateTask(edit.before.id!, edit.toPatch()))
                      : null,
                  onDelete: editable ? (t) => _delete(data, t) : null,
                  today: today,
                  sequences: data.sequences,
                  onDay: (day) => _openDay(day, schedule, lines, history, jobs),
                  onTask: (task) => AppBottomSheet.show<void>(
                    context,
                    builder: (_) => TaskSheet(task: task, history: history),
                  ),
                ),
                if (editable) _actions(data),
              ] else if (data.error == null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AppText(
                          widget.isContractor ? 'Chưa có lịch thi công' : 'Thợ chưa tạo lịch',
                          textAlign: TextAlign.left,
                        ),
                        if (editable)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: AppButton(
                              key: const Key('create-schedule'),
                              title: 'Tạo lịch',
                              height: 42,
                              onPressed: () => _create(lines, history),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              if (_saving) const LinearProgressIndicator(minHeight: 2),
              const SizedBox(height: 12),
              AppText(
                'Hoàn thành chung: ${p['overallPct']}%',
                fontSize: 20,
                fontWeight: FontWeight.w700,
                textAlign: TextAlign.left,
              ),
              const SizedBox(height: 6),
              LinearProgressIndicator(value: (double.tryParse('${p['overallPct']}') ?? 0) / 100, minHeight: 8),
              const SizedBox(height: 12),
              ProgressJournal(
                key: const ValueKey('main-journal'),
                projectId: widget.projectId,
                repository: _schedule,
                lines: lines,
                history: history,
                pick: widget.pick,
                camera: widget.camera,
                editable: editable && schedule == null,
                canChangePercent: widget.canChangePercent,
                onSaved: _changed,
              ),
              const Divider(height: 32),
              const AppText('Nhật ký', fontSize: 18, fontWeight: FontWeight.w700, textAlign: TextAlign.left),
              const SizedBox(height: 8),
              for (final entry in history) ProgressHistoryEntry(entry: entry, jobs: jobs),
            ],
          ),
        ),
      );
    },
  );

  /// F1 [8]: giới hạn theo ngày làm, vẫn tra toàn bộ lịch sử khi nhắc ảnh hoàn thành.
  Future<void> _openDay(
    DateTime day,
    ProjectSchedule schedule,
    List<Json> lines,
    List<Json> history,
    Map<Object, String> jobs,
  ) async {
    final iso = ScheduleGeometry.iso(day);
    final future = day.isAfter(ScheduleGeometry.vietnamDay(DateTime.now()));
    final tasks = schedule.tasks.where((t) => t.start.compareTo(iso) <= 0 && iso.compareTo(t.end) <= 0).toList();
    // F1 [9]: ghi bù tiến độ việc chậm vào nhật ký hôm nay.
    final lateIndex = tasks.length;
    if (day == ScheduleGeometry.vietnamDay(DateTime.now())) {
      tasks.addAll(schedule.tasks.where((t) => t.end.compareTo(iso) < 0 && !t.done && t.percent < 100));
    }
    final indices = tasks.map((t) => t.lineIndex).toSet();
    bool changed = false;
    await AppBottomSheet.show<void>(
      context,
      builder: (sheet) => AppBottomSheet(
        title: ScheduleGeometry.label(day),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ProgressJournal(
                projectId: widget.projectId,
                repository: _schedule,
                lines: lines.where((l) => indices.contains(l['index'])).toList(),
                history: history,
                day: day,
                lateIndex: lateIndex,
                tasks: tasks,
                pick: widget.pick,
                camera: widget.camera,
                editable: editable && !future,
                canChangePercent: widget.canChangePercent,
                onPartial: () => changed = true,
                onSaved: () {
                  changed = true;
                  Navigator.pop(sheet);
                },
              ),
              if (!future)
                for (final entry in history.where((e) => journalDate(e) == iso))
                  ProgressHistoryEntry(entry: entry, jobs: jobs),
            ],
          ),
        ),
      ),
    );
    if (changed) _changed();
  }
}
