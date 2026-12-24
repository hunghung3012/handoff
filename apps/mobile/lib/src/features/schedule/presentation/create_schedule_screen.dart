import 'dart:async';

import 'package:flutter/material.dart';

import '../../../common/common.dart';
import '../../../core/result/result.dart';
import '../../quotes/data/quotes_repository.dart';
import '../data/schedule_repository.dart';
import '../domain/schedule.dart';
import '../domain/schedule_geometry.dart';
import '../domain/schedule_shift.dart';
import 'schedule_chart.dart';
import 'schedule_forms.dart';
import 'task_sheet.dart';

/// F1 [9]: chỉ ghi lịch khi thợ chốt. Thay đổi ngày trên các thanh nằm trong bộ nhớ.
class CreateScheduleScreen extends StatefulWidget {
  const CreateScheduleScreen({
    super.key,
    required this.projectId,
    required this.repository,
    required this.quote,
    required this.lines,
    required this.history,
  });
  final String projectId;
  final ScheduleRepository repository;
  final Json quote;
  final List<Json> lines, history;

  @override
  State<CreateScheduleScreen> createState() => _CreateScheduleScreenState();
}

class _CreateScheduleScreenState extends State<CreateScheduleScreen> {
  final _workers = TextEditingController();
  late final Json _terms = widget.quote['terms'] as Json? ?? {};
  late final Json _saved = _terms['schedule'] as Json? ?? {};
  late bool _sunday = _saved['workSunday'] == true;
  DateTime? _start;
  Timer? _timer;
  List<ScheduleTask> _tasks = [];
  ({String start, int workers, bool sunday})? _planned;
  bool _edited = false, _dirty = false, _loading = false, _saving = false;
  int _generation = 0;
  String? _error;

  String get _quoteId => widget.quote['id'];
  int get _count => int.tryParse(_workers.text) ?? 0;
  bool get _ready => _count > 0 && _count <= 100 && _start != null;
  ({String start, int workers, bool sunday}) get _input =>
      (start: ScheduleGeometry.iso(_start!), workers: _count, sunday: _sunday);
  bool get _different => !_ready || _planned != _input;

  @override
  void initState() {
    super.initState();
    _workers.text = '${_saved['workers'] ?? ''}';
    final start = _terms['startDate'] as String?;
    if (start != null && start.isNotEmpty) _start = scheduleDate(start);
    if (_ready) _plan();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _workers.dispose();
    super.dispose();
  }

  void _changed() {
    _timer?.cancel();
    _generation++;
    setState(() {
      _dirty = true;
      _loading = false;
      _error = null;
      if (_ready && _different && !_edited) {
        _loading = true;
        _timer = Timer(const Duration(milliseconds: 400), _plan);
      }
    });
  }

  Future<void> _plan() async {
    if (!_ready) return;
    final stamp = ++_generation;
    if (_edited &&
        !await confirmSchedule(
          context,
          'Xếp lại lịch?',
          'Xếp lại',
          content: 'Các ngày đã chỉnh trên biểu đồ sẽ được thay bằng lịch gợi ý.',
        )) {
      if (mounted) {
        setState(() {
          _start = scheduleDate(_planned!.start);
          _workers.text = '${_planned!.workers}';
          _sunday = _planned!.sunday;
          _error = null;
        });
      }
      return;
    }
    if (!mounted) return;
    final input = _input;
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await widget.repository.preview(
      _quoteId,
      input.start,
      ScheduleOptions.fromJson({..._saved, 'workSunday': input.sunday, 'workers': input.workers}),
    );
    if (!mounted || stamp != _generation) return;
    setState(() {
      _loading = false;
      switch (result) {
        case Err(:final error):
          _error = error.message;
        case Ok(:final value):
          final progress = {for (final l in widget.lines) l['index']: l['percent'] as num};
          _tasks = [for (final t in value.tasks) t.reschedule(progress: progress[t.lineIndex])];
          _planned = input;
          _edited = false;
      }
    });
  }

  /// F1 [9]: cho dòng vừa đổi thợ đứng đầu để estimator tính riêng, không dùng phần ngày từ việc trước.
  Future<DateTime?> _recalculate(ScheduleTask task, int workers) async {
    setState(() => _saving = true);
    final result = await widget.repository.preview(
      _quoteId,
      task.start,
      ScheduleOptions(workers: _count, workSunday: _sunday, workersByRef: {task.ref: workers}, order: [task.ref]),
    );
    if (!mounted) return null;
    setState(() => _saving = false);
    if (result case Err(:final error)) {
      context.toast(error.message);
      return null;
    }
    final line = (result as Ok<SchedulePreview>).value.tasks.where((t) => t.ref == task.ref).firstOrNull;
    if (line == null) {
      context.toast('Không tìm thấy việc trong báo giá.');
      return null;
    }
    return line.basis == 'default' ? task.lastDay : line.lastDay;
  }

  Future<void> _save() async {
    if (_saving || _different || _tasks.isEmpty) return;
    setState(() => _saving = true);
    final result = await widget.repository.create(
      widget.projectId,
      quoteId: _quoteId,
      workers: _count,
      workSunday: _sunday,
      tasks: _tasks,
    );
    if (!mounted) return;
    if (result case Err(:final error)) {
      context.toast(error.message);
      final existing = error.status == 409 ? await widget.repository.get(widget.projectId) : null;
      if (!mounted) return;
      if (existing is! Ok<ProjectSchedule?> || existing.value == null) {
        setState(() => _saving = false);
        return;
      }
    }
    Navigator.pop(context, true);
  }

  Future<void> _leave() async {
    if (_saving) return;
    if (!_dirty || await confirmSchedule(context, 'Bỏ thay đổi?', 'Bỏ', content: 'Lịch nháp chưa được lưu.')) {
      if (mounted) Navigator.pop(context, false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final end = _tasks.map((t) => t.lastDay).fold<DateTime?>(null, (d, t) => d == null || t.isAfter(d) ? t : d);
    return PopScope<bool>(
      canPop: !_dirty && !_saving,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppPageHeader(title: 'Tạo lịch', onBack: _leave),
        body: SafeArea(
          child: AbsorbPointer(
            absorbing: _saving,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ScheduleDateField(
                    key: const Key('plan-start'),
                    label: 'Bắt đầu',
                    date: _start,
                    onChange: (date) {
                      _start = date;
                      _changed();
                    },
                  ),
                  const SizedBox(height: 10),
                  ScheduleTeamFields(
                    workers: _workers,
                    sunday: _sunday,
                    onChanged: _changed,
                    onSunday: (v) {
                      _sunday = v;
                      _changed();
                    },
                  ),
                  if (!_ready)
                    const AppText(
                      'Chọn ngày bắt đầu và nhập từ 1 đến 100 thợ.',
                      fontSize: 13,
                      textAlign: TextAlign.left,
                    ),
                  if (_loading) const LinearProgressIndicator(),
                  if (_error != null)
                    AppText(_error, textColor: Theme.of(context).colorScheme.error, textAlign: TextAlign.left),
                  if (_ready && !_loading && (_error != null || _edited && _different))
                    TextButton(onPressed: _plan, child: Text(_error != null ? 'Thử lại' : 'Xếp lại lịch')),
                  if (end != null && !_different) ...[
                    ScheduleChart(
                      key: ValueKey(_planned),
                      tasks: _tasks,
                      initialDay: _start,
                      workSunday: _sunday,
                      recalculateDraft: _recalculate,
                      today: ScheduleGeometry.vietnamDay(DateTime.now()),
                      onTask: (t) => AppBottomSheet.show<void>(
                        context,
                        builder: (_) => TaskSheet(task: t, history: widget.history),
                      ),
                      onEdit: (edit) async => setState(() {
                        _tasks = edit.apply(_tasks);
                        _dirty = _edited = true;
                      }),
                    ),
                    AppText(
                      'Dự kiến xong: ${ScheduleGeometry.label(end)}',
                      fontWeight: FontWeight.w600,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      textAlign: TextAlign.left,
                    ),
                    for (final t in _tasks.where((t) => t.basis == 'default'))
                      AppText(
                        '${t.name} · ước lượng',
                        textAlign: TextAlign.left,
                        fontSize: 13,
                        textColor: ColorName.gray55,
                      ),
                    const SizedBox(height: 10),
                    AppButton(
                      key: const Key('use-schedule'),
                      title: 'Dùng lịch này',
                      isLoading: _saving,
                      onPressed: _save,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
