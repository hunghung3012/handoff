import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/features/schedule/domain/schedule_geometry.dart';

void main() {
  for (final week in [false, true]) {
    test('F1 [8] ngày ↔ px, làm tròn và vùng chạm (tuần = $week)', () {
      final axis = ScheduleGeometry(DateTime(2024, 2, 28, 23, 59), week: week);
      final w = week ? 12.0 : 36.0;
      expect(axis.dayWidth, w);
      expect(axis.x(DateTime.utc(2024, 3, 1)), 2 * w);
      expect(axis.dayAt(-.1), DateTime.utc(2024, 2, 27));
      expect(axis.dayAt(2 * w - .01), DateTime.utc(2024, 2, 29));
      for (final i in [-7, 0, 1, 2, 366]) {
        expect(axis.dayAt(axis.x(axis.day(i))), axis.day(i));
      }
      expect(axis.snap(.49 * w), 0);
      expect(axis.snap(.5 * w), 1);
      expect(axis.snap(-1.5 * w), -2);
      final short = axis.span(axis.day(1), axis.day(1));
      expect(short.width, w);
      expect(short.touchWidth, 44);
      expect(short.contains(1.5 * w - 22), isTrue);
      expect(short.contains(1.5 * w + 22), isFalse);
      final long = axis.span(axis.day(-2), axis.day(3));
      expect(long.width, 6 * w);
      expect(long.touchWidth, long.width);
    });
  }

  test('F1 [8] ngày Việt Nam đổi lúc 17h UTC', () {
    expect(ScheduleGeometry.vietnamDay(DateTime.utc(2026, 12, 31, 16, 59)), DateTime.utc(2026, 12, 31));
    expect(ScheduleGeometry.vietnamDay(DateTime.utc(2026, 12, 31, 17)), DateTime.utc(2027));
  });
}
