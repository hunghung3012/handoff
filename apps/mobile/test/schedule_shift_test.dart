import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/features/schedule/domain/schedule.dart';
import 'package:handoff_mobile/src/features/schedule/domain/schedule_shift.dart';

/// F1 [9]: cùng dữ liệu với services/estimator/tests/test_schedule.py.
void main() {
  const mon = '2026-12-21',
      fri = '2026-12-25',
      sat = '2026-12-26',
      sun = '2026-12-27',
      next = '2026-12-28',
      tue = '2026-12-29',
      wed = '2026-12-30';
  ScheduleTask task(String ref, String start, String end, {bool done = false, num percent = 0, String kind = 'work'}) =>
      ScheduleTask(
        ref: ref,
        name: ref,
        start: start,
        end: end,
        kind: 'line',
        dayKind: kind,
        basis: 'manual',
        workers: 1,
        done: done,
        percent: percent,
      );
  Map<String, (String, String)> shift(List<ScheduleTask> tasks, {String end = next, bool sunday = false}) => {
    for (final t in shiftFollowing(tasks, 'a', scheduleDate(end), sunday).values) t.ref: (t.start, t.end),
  };

  test('shift_following_incomplete_work_and_wait_only', () {
    expect(
      shift([
        task('a', mon, fri),
        task('parallel', mon, next),
        task('same-day', fri, sat),
        task('same-day-only', fri, fri),
        task('done', sat, sat, done: true),
        task('complete', sat, next, percent: 100),
        task('work', sat, next, percent: 20),
        task('wait', sat, sun, kind: 'wait'),
        task('wait-sunday', sun, tue, kind: 'wait'),
      ]),
      {'same-day': (next, tue), 'work': (tue, wed), 'wait': (tue, wed), 'wait-sunday': (tue, '2026-12-31')},
    );
  });

  test('shift_wait_preserves_calendar_length_across_sunday', () {
    expect(
      shift([task('a', mon, '2026-12-24'), task('dry', fri, sat, kind: 'wait'), task('work', fri, sat)], end: fri),
      {'dry': (sat, sun), 'work': (sat, next)},
    );
  });

  test('shift_sunday_toggle_and_earlier_end', () {
    final tasks = [task('a', fri, sat), task('b', next, tue)];
    for (final day in [mon, fri, sat, sun]) {
      expect(shift(tasks, end: day), isEmpty);
    }
    expect(shift(tasks, end: sun, sunday: true), {'b': (tue, wed)});
  });

  test('bad_shift', () {
    final a = task('a', mon, sat);
    for (final tasks in <List<ScheduleTask>>[
      [],
      [task('b', mon, mon)],
      [a, a],
      [task('a', sat, mon)],
      [a, task('b', next, next, percent: 101)],
      [a, task('b', '9999-12-31', '9999-12-31')],
      [a, for (var i = 0; i < 200; i++) task('$i', next, next)],
    ]) {
      expect(() => shift(tasks), throwsArgumentError);
    }
  });

  test('workday_arithmetic_matches_daily_walk', () {
    for (final sunday in [true, false]) {
      for (int i = 0; i < 7; i++) {
        final start = DateTime.utc(2024, 2, 26 + i);
        var current = start;
        for (int n = 1; n <= 24; n++) {
          current = current.add(const Duration(days: 1));
          if (!sunday && current.weekday == 7) current = current.add(const Duration(days: 1));
          expect(advanceWork(start, n, sunday), current);
        }
      }
    }
  });
}
