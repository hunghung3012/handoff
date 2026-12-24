import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/result/result.dart';
import '../data/schedule_repository.dart';
import '../domain/schedule.dart';

/// F1 [7]: màn báo giá giữ bản nháp khi chuyển tab, cuộn xa hoặc preview chưa về.
class QuoteScheduleDraft extends ChangeNotifier {
  QuoteScheduleDraft(this._repository, this._markDirty);

  final ScheduleRepository Function() _repository;
  final VoidCallback _markDirty;
  final workers = TextEditingController();
  late String _quoteId, _start;
  Timer? _timer;
  int _generation = 0;
  bool workSunday = false;
  List<String>? _order;
  final _days = <String, int>{};
  final _workersByRef = <String, int>{};
  final _free = <FreeTask>[];
  List<ScheduleTask> tasks = [];
  String? endDate, error;
  bool loading = false;
  bool adjusted = false;

  int? get _count => int.tryParse(workers.text);
  bool get invalidWorkers => workers.text.isNotEmpty && (_count == null || _count! < 1 || _count! > 100);
  bool get ready => _start.isNotEmpty && workers.text.isNotEmpty && !invalidWorkers;
  bool get needsStart => _start.isEmpty && workers.text.isNotEmpty && !invalidWorkers;
  bool get canAdd => tasks.length < 200 && _free.length < 50;
  int daysFor(ScheduleTask t) => _days[t.ref] ?? t.workDays!;

  ScheduleOptions? get options => !ready
      ? null
      : ScheduleOptions(
          workers: _count!,
          workSunday: workSunday,
          order: _order?.toList(),
          days: Map.of(_days),
          workersByRef: Map.of(_workersByRef),
          freeTasks: List.of(_free),
        );

  void reset(String quoteId, String start, Map<String, dynamic>? saved) {
    final config = saved == null ? null : ScheduleOptions.fromJson(saved);
    _quoteId = quoteId;
    _start = start;
    workers.text = config?.workers.toString() ?? '';
    workSunday = config?.workSunday ?? false;
    _order = config?.order;
    _days
      ..clear()
      ..addAll(config?.days ?? const {});
    _workersByRef
      ..clear()
      ..addAll(config?.workersByRef ?? const {});
    _free
      ..clear()
      ..addAll(config?.freeTasks ?? const []);
    adjusted = false;
    tasks = [];
    _refresh();
  }

  void startChanged(String start) {
    _start = start;
    _refresh();
  }

  void toggleSunday(bool value) {
    workSunday = value;
    changed();
  }

  void changed() {
    _markDirty();
    _refresh();
  }

  /// F1 [7]: vô hiệu hoá kết quả cũ ngay khi gõ, kể cả trong 400 ms đang chờ.
  void _refresh() {
    _timer?.cancel();
    final generation = ++_generation;
    endDate = null;
    error = null;
    loading = ready;
    if (ready) {
      _timer = Timer(const Duration(milliseconds: 400), () => _preview(generation));
    }
    notifyListeners();
  }

  void retry() {
    _timer?.cancel();
    error = null;
    loading = true;
    notifyListeners();
    _preview(++_generation);
  }

  Future<void> _preview(int generation) async {
    final result = await _repository().preview(_quoteId, _start, options!);
    if (generation != _generation) return;
    loading = false;
    switch (result) {
      case Err(:final error):
        this.error = error.message;
      case Ok(:final value):
        tasks = value.tasks.toList();
        endDate = value.endDate;
        if (value.removedRefs.isNotEmpty || value.addedRefs.isNotEmpty) {
          adjusted = true;
          final refs = tasks.map((t) => t.ref).toSet();
          _days.removeWhere((ref, _) => !refs.contains(ref));
          _workersByRef.removeWhere((ref, _) => !refs.contains(ref));
          _free.removeWhere((task) => !refs.contains(task.ref));
          if (_order != null) _order = refs.toList();
          _markDirty();
        }
    }
    notifyListeners();
  }

  void changeDays(ScheduleTask task, int delta) {
    final days = daysFor(task) + delta;
    if (days < 1 || days > 3650) return;
    final index = _free.indexWhere((t) => t.ref == task.ref);
    if (index == -1) {
      _days[task.ref] = days;
    } else {
      final old = _free[index];
      _free[index] = FreeTask(id: old.id, name: old.name, kind: old.kind, days: days);
      _days.remove(task.ref);
      tasks[tasks.indexOf(task)] = _freeRow(_free[index]);
    }
    changed();
  }

  void reorder(int from, int to) {
    if (to > from) to--;
    if (from == to) return;
    tasks.insert(to, tasks.removeAt(from));
    _order = [for (final t in tasks) t.ref];
    changed();
  }

  ScheduleTask _freeRow(FreeTask t) => ScheduleTask(
    ref: t.ref,
    kind: 'free',
    dayKind: t.kind,
    basis: 'manual',
    name: t.name,
    start: _start,
    end: _start,
    workers: _count!,
    workDays: t.days,
  );

  void insert(FreeTask task, String? after) {
    final index = after == null ? 0 : tasks.indexWhere((t) => t.ref == after) + 1;
    _free.add(task);
    tasks.insert(index, _freeRow(task));
    _order = [for (final t in tasks) t.ref];
    changed();
  }

  void remove(String ref) {
    _free.removeWhere((t) => t.ref == ref);
    tasks.removeWhere((t) => t.ref == ref);
    _days.remove(ref);
    _workersByRef.remove(ref);
    _order = _order?.where((value) => value != ref).toList();
    changed();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _generation++;
    workers.dispose();
    super.dispose();
  }
}
