import 'dart:math' as math;

/// F1 [8]: ngày trên trục là ngày dân sự, luôn chuẩn hoá về nửa đêm UTC.
class ScheduleGeometry {
  ScheduleGeometry(DateTime first, {this.week = false}) : origin = date(first);

  final DateTime origin;
  final bool week;
  static const nameWidth = 112.0;
  static const rowHeight = 44.0;
  static const minTouch = 44.0;
  double get dayWidth => week ? 12 : 36;

  static DateTime date(DateTime d) => DateTime.utc(d.year, d.month, d.day);
  static DateTime vietnamDay(DateTime instant) => date(instant.toUtc().add(const Duration(hours: 7)));
  static String iso(DateTime d) => date(d).toIso8601String().substring(0, 10);
  static String label(DateTime d) => '${d.day}/${d.month}/${d.year}';

  double x(DateTime day) => date(day).difference(origin).inDays * dayWidth;
  DateTime day(int index) => origin.add(Duration(days: index));
  DateTime dayAt(double px) => day((px / dayWidth).floor());
  int snap(double deltaPx) => (deltaPx / dayWidth).round();

  /// F1 [8]: tính cả ngày cuối. Vùng chạm rộng hơn thanh ngắn, không đổi độ dài vẽ.
  ScheduleSpan span(DateTime start, DateTime end) => ScheduleSpan(x(start), x(end) + dayWidth);
}

class ScheduleSpan {
  const ScheduleSpan(this.left, this.right) : assert(right > left);
  final double left, right;
  double get width => right - left;
  double get touchWidth => math.max(width, ScheduleGeometry.minTouch);
  double get touchLeft => left - (touchWidth - width) / 2;
  bool contains(double x) => x >= touchLeft && x < touchLeft + touchWidth;
}
