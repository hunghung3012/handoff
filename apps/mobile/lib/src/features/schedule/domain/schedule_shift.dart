import 'dart:math' as math;

import 'schedule.dart';
import 'schedule_geometry.dart';

/// F1 [9]: lịch dân sự UTC, cùng cách đếm ngày với estimator.schedule._work_number.
DateTime scheduleDate(String iso) => DateTime.parse('${iso}T00:00:00Z');

int _workNumber(DateTime date, bool sunday) {
  final n = date.difference(DateTime.utc(1)).inDays + 1;
  return sunday ? n : n - n ~/ 7;
}

/// F1 [9]: tiến số ngày làm sau mốc, Chủ nhật nghỉ thì ngày đầu tiên là thứ Hai.
DateTime advanceWork(DateTime date, int count, bool sunday) {
  if (!sunday) {
    if (date.weekday == 7) {
      date = date.add(const Duration(days: 1));
      count = math.max(0, count - 1);
    }
    count += (date.weekday - 1 + count) ~/ 6;
  }
  final result = date.add(Duration(days: count));
  if (result.year > 9999 || result.year < 1) throw ArgumentError('Ngày ngoài phạm vi lịch');
  return result;
}

extension TaskDates on ScheduleTask {
  DateTime get firstDay => scheduleDate(start);
  DateTime get lastDay => scheduleDate(end);
  int durationDays(bool sunday) {
    final all = sunday || dayKind == 'wait';
    return _workNumber(lastDay, all) - _workNumber(firstDay.subtract(const Duration(days: 1)), all);
  }

  ScheduleTask reschedule({DateTime? first, DateTime? last, int? team, num? progress}) => ScheduleTask(
    ref: ref,
    id: id,
    kind: kind,
    dayKind: dayKind,
    name: name,
    workers: team ?? workers,
    start: first == null ? start : ScheduleGeometry.iso(first),
    end: last == null ? end : ScheduleGeometry.iso(last),
    basis: basis,
    laborCong: laborCong,
    lineIndex: lineIndex,
    changeOrderId: changeOrderId,
    percent: progress ?? percent,
    done: done || progress == 100,
    status: first == null && last == null ? status : null,
  );

  String stateOn(DateTime day) {
    if (status != null) return status!;
    if (done || percent == 100) return 'done';
    if (lastDay.isBefore(day)) return 'late';
    return percent > 0 || !firstDay.isAfter(day) ? 'doing' : 'todo';
  }
}

/// F1 [9]: chỉ trả các việc nối sau bị dời, lấy toàn bộ mốc trước khi sửa.
Map<String, ScheduleTask> shiftFollowing(List<ScheduleTask> tasks, String ref, DateTime newEnd, bool workSunday) {
  if (tasks.isEmpty ||
      tasks.length > 200 ||
      tasks.map((t) => t.ref).toSet().length != tasks.length ||
      !tasks.any((t) => t.ref == ref) ||
      tasks.any((t) => t.firstDay.isAfter(t.lastDay) || t.percent < 0 || t.percent > 100)) {
    throw ArgumentError('Danh sách việc không hợp lệ');
  }
  final old = tasks.firstWhere((t) => t.ref == ref).lastDay;
  final delay = _workNumber(ScheduleGeometry.date(newEnd), workSunday) - _workNumber(old, workSunday);
  final moved = <String, ScheduleTask>{};
  if (delay <= 0) return moved;
  for (final t in tasks) {
    if (t.done || t.percent == 100 || t.firstDay.isBefore(old) || !t.lastDay.isAfter(old)) continue;
    final first = advanceWork(t.firstDay, delay, workSunday);
    final last = t.dayKind == 'wait'
        ? advanceWork(first, t.lastDay.difference(t.firstDay).inDays, true)
        : advanceWork(t.lastDay, delay, workSunday);
    moved[t.ref] = t.reschedule(first: first, last: last);
  }
  return moved;
}

/// F1 [9]: thay các thanh trên bản xem ngay, chỉ gửi một PATCH cho thanh người dùng sửa.
class ScheduleEdit {
  ScheduleEdit(this.before, this.after, this.following);
  final ScheduleTask before, after;
  final Map<String, ScheduleTask> following;

  List<ScheduleTask> apply(List<ScheduleTask> tasks) => [
    for (final t in tasks) t.ref == before.ref ? after : following[t.ref] ?? t,
  ];

  Map<String, dynamic> toPatch() => {
    if (before.start != after.start || before.end != after.end) ...{'start': after.start, 'end': after.end},
    if (before.workers != after.workers) 'workers': after.workers,
    'shiftFollowing': following.isNotEmpty,
  };
}
