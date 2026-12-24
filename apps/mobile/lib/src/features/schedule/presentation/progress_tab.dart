import 'package:flutter/material.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/network/api_client.dart';
import '../../../core/result/result.dart';
import '../../change_orders/change_orders_repository.dart' show ChangeOrdersRepository;
import '../../payments/data/payments_repository.dart';
import '../data/schedule_repository.dart';
import '../domain/schedule.dart';
import '../domain/schedule_geometry.dart';
import 'progress_journal.dart';
import 'progress_photos.dart';
import 'schedule_chart.dart';
import 'task_sheet.dart';

/// F1 [8]: giữ riêng lỗi lịch để tiến độ và nhật ký vẫn dùng được.
class _Progress {
  _Progress({this.progress, this.schedule, this.notice, this.error, this.sequences = const {}});
  final Json? progress;
  final ProjectSchedule? schedule;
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
      return SingleChildScrollView(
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
                      AppText(schedule == null ? 'Không tải được lịch. ${data.error}' : data.error),
                      TextButton(onPressed: _loader.load, child: const Text('Thử lại')),
                    ],
                  ),
                ),
              ),
            if (schedule != null)
              ScheduleChart(
                tasks: schedule.tasks,
                today: today,
                sequences: data.sequences,
                onDay: (day) => _openDay(day, schedule, lines, history, jobs),
                onTask: (task) => AppBottomSheet.show<void>(
                  context,
                  builder: (_) => TaskSheet(task: task, history: history),
                ),
              )
            else if (data.error == null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: AppText(widget.isContractor ? 'Chưa có lịch thi công' : 'Thợ chưa tạo lịch'),
                ),
              ),
            const SizedBox(height: 12),
            AppText('Hoàn thành chung: ${p['overallPct']}%', fontSize: 20, fontWeight: FontWeight.w700),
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
            const AppText('Nhật ký', fontSize: 18, fontWeight: FontWeight.w700),
            const SizedBox(height: 8),
            for (final entry in history) ProgressHistoryEntry(entry: entry, jobs: jobs),
          ],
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
