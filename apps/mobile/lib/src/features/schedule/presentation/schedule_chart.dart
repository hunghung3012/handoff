import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../common/common.dart';
import '../domain/schedule.dart';
import '../domain/schedule_geometry.dart';

const _names = ScheduleGeometry.nameWidth;
const _row = ScheduleGeometry.rowHeight;
const _header = 68.0;

const taskStatuses = {
  'done': ('Xong', Color(0xff15803d)),
  'doing': ('Đang làm', ColorName.primary),
  'late': ('Chậm', Color(0xffea7308)),
  'todo': ('Chưa làm', ColorName.gray77),
};

/// F1 [8]: chỉ dựng cột ngày trong khung nhìn. Đầu ngày và hàng dùng chung một trục cuộn.
class ScheduleChart extends StatefulWidget {
  const ScheduleChart({
    super.key,
    required this.tasks,
    required this.today,
    required this.onDay,
    required this.onTask,
    this.sequences = const {},
  });
  final List<ScheduleTask> tasks;
  final DateTime today;
  final ValueChanged<DateTime> onDay;
  final ValueChanged<ScheduleTask> onTask;
  final Map<String, int> sequences;

  @override
  State<ScheduleChart> createState() => _ScheduleChartState();
}

class _ScheduleChartState extends State<ScheduleChart> with AutomaticKeepAliveClientMixin {
  bool _week = false;
  late ScheduleGeometry _axis;
  late double _width;
  late final ScrollController _scroll;
  @override
  bool get wantKeepAlive => true;

  void _range() {
    var first = ScheduleGeometry.date(widget.today);
    var last = first;
    for (final t in widget.tasks) {
      final start = ScheduleGeometry.date(DateTime.parse(t.start));
      final end = ScheduleGeometry.date(DateTime.parse(t.end));
      if (start.isBefore(first)) first = start;
      if (end.isAfter(last)) last = end;
    }
    _axis = ScheduleGeometry(first.subtract(const Duration(days: 3)), week: _week);
    _width = _axis.x(last) + 14 * _axis.dayWidth;
  }

  double get _todayX => _axis.x(widget.today) - 2 * _axis.dayWidth;

  @override
  void initState() {
    super.initState();
    _range();
    _scroll = ScrollController(initialScrollOffset: _todayX, keepScrollOffset: false);
  }

  @override
  void didUpdateWidget(ScheduleChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tasks != widget.tasks || oldWidget.today != widget.today) _resize(_week);
  }

  void _resize(bool week) {
    final anchor = _axis.dayAt(_scroll.hasClients ? _scroll.offset : _todayX);
    _week = week;
    _range();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _scroll.jumpTo(_axis.x(anchor).clamp(0.0, _scroll.position.maxScrollExtent));
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final height = math.min(MediaQuery.sizeOf(context).height * .55, 48 + _header + _row * widget.tasks.length);
    return SizedBox(
      height: height,
      child: Column(
        children: [
          SizedBox(
            height: 48,
            child: Row(
              children: [
                const Expanded(
                  child: AppText('Lịch thi công', textAlign: TextAlign.left, fontWeight: FontWeight.bold),
                ),
                for (final week in [false, true])
                  TextButton(
                    style: TextButton.styleFrom(
                      backgroundColor: week == _week ? ColorName.grayF3 : null,
                      foregroundColor: week == _week ? ColorName.primary : ColorName.gray55,
                    ),
                    onPressed: () {
                      if (week != _week) setState(() => _resize(week));
                    },
                    child: Text(week ? 'Tuần' : 'Ngày'),
                  ),
              ],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final width = box.maxWidth;
                return SingleChildScrollView(
                  key: const Key('schedule-horizontal'),
                  controller: _scroll,
                  scrollDirection: Axis.horizontal,
                  physics: const ClampingScrollPhysics(),
                  child: SizedBox(
                    width: math.max(width, _names + _width),
                    child: AnimatedBuilder(
                      animation: _scroll,
                      builder: (_, _) {
                        final offset = _scroll.hasClients ? _scroll.offset : _scroll.initialScrollOffset;
                        return Stack(
                          children: [
                            Positioned(
                              left: offset,
                              width: width,
                              top: 0,
                              bottom: 0,
                              child: Column(
                                children: [
                                  SizedBox(
                                    height: _header,
                                    child: _strip(
                                      offset,
                                      TextButton(
                                        onPressed: () => widget.onDay(widget.today),
                                        child: const Text('Hôm nay'),
                                      ),
                                      _days(offset, width - _names),
                                    ),
                                  ),
                                  Expanded(
                                    child: ListView.builder(
                                      key: const Key('schedule-rows'),
                                      primary: false,
                                      padding: EdgeInsets.zero,
                                      itemExtent: _row,
                                      itemCount: widget.tasks.length,
                                      itemBuilder: (_, i) => _task(widget.tasks[i], offset, width),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _strip(double offset, Widget name, List<Widget> cells) => Row(
    children: [
      SizedBox(width: _names, child: name),
      Expanded(
        child: ClipRect(
          child: CustomPaint(
            painter: _Grid(_axis, offset, widget.today),
            child: Stack(fit: StackFit.expand, children: cells),
          ),
        ),
      ),
    ],
  );

  List<Widget> _days(double offset, double width) {
    final w = _axis.dayWidth;
    final first = (offset / w).floor();
    final result = <Widget>[];
    for (var i = first; i < ((offset + width) / w).ceil(); i++) {
      final d = _axis.day(i);
      final left = i * w - offset;
      if (i == first || d.day == 1) {
        final end = _axis.x(DateTime.utc(d.year, d.month + 1)) - offset;
        final x = math.max(left, 0.0);
        result.add(
          Positioned(
            left: x,
            top: 2,
            width: math.min(end, width) - x,
            height: 18,
            child: FittedBox(
              alignment: Alignment.centerLeft,
              fit: BoxFit.scaleDown,
              child: AppText('Tháng ${d.month}/${d.year}', fontSize: 12, fontWeight: FontWeight.bold),
            ),
          ),
        );
      }
      final weekday = d.weekday == 7 ? 'CN' : 'T${d.weekday + 1}';
      result.add(
        Positioned(
          left: left,
          width: w,
          bottom: 0,
          height: 48,
          child: Semantics(
            label: '$weekday, ${ScheduleGeometry.label(d)}',
            button: true,
            child: InkWell(
              key: Key('day-${ScheduleGeometry.iso(d)}'),
              onTap: () => widget.onDay(d),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final label in [weekday, '${d.day}'])
                    SizedBox(
                      height: 21,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: AppText(
                          label,
                          fontSize: 12,
                          fontWeight: d == widget.today ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return result;
  }

  Widget _task(ScheduleTask task, double offset, double width) {
    final start = DateTime.parse(task.start);
    final end = DateTime.parse(task.end);
    final span = _axis.span(start, end);
    final (status, color) = taskStatuses[task.status] ?? taskStatuses['todo']!;
    final seq = widget.sequences[task.changeOrderId];
    final name = task.kind == 'change_order' ? 'PS${seq == null ? '' : ' #$seq'} · ${task.name}' : task.name;
    final info = '$status · ${task.percent.round()}%';
    void open() => widget.onTask(task);
    final label = '$name, ${ScheduleGeometry.label(start)} đến ${ScheduleGeometry.label(end)}, $info';
    return Semantics(
      key: Key('task-${task.ref}'),
      button: true,
      label: label,
      onTap: open,
      excludeSemantics: true,
      child: _strip(
        offset,
        InkWell(
          onTap: open,
          child: Padding(
            padding: const EdgeInsets.only(right: 5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: AppText(
                      name,
                      fontSize: 11,
                      maxLines: 2,
                      textAlign: TextAlign.left,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                SizedBox(
                  height: 16,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: AppText(info, fontSize: 11, textColor: ColorName.gray55),
                  ),
                ),
              ],
            ),
          ),
        ),
        [
          if (span.touchLeft + span.touchWidth > offset && span.touchLeft < offset + width - _names)
            Positioned(
              left: span.touchLeft - offset,
              width: span.touchWidth,
              top: 0,
              bottom: 0,
              child: GestureDetector(
                key: Key('bar-${task.ref}'),
                behavior: HitTestBehavior.opaque,
                onTap: open,
                child: Center(child: _bar(task, span.width, info, color)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _bar(ScheduleTask task, double width, String info, Color color) {
    final free = task.kind == 'free';
    final doing = task.status == 'doing';
    return Container(
      width: width,
      height: 26,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: free
            ? Colors.white
            : doing
            ? color.withValues(alpha: .25)
            : color,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: free ? ColorName.grayAA : color),
      ),
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          if (doing && !free)
            FractionallySizedBox(
              widthFactor: task.percent / 100,
              heightFactor: 1,
              child: const ColoredBox(color: ColorName.primary),
            ),
          if (width >= 32)
            Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: AppText(
                  width >= 90 ? info : '${task.percent.round()}%',
                  fontSize: 11,
                  textColor: free || doing ? ColorName.black07 : Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// F1 [8]: vẽ lưới, Chủ nhật và mốc hôm nay trong phần đang thấy.
class _Grid extends CustomPainter {
  _Grid(this.axis, this.offset, this.today);
  final ScheduleGeometry axis;
  final double offset;
  final DateTime today;

  @override
  void paint(Canvas canvas, Size size) {
    final w = axis.dayWidth;
    final line = Paint()..color = ColorName.grayE8;
    final sunday = Paint()..color = ColorName.grayF3;
    for (int i = (offset / w).floor(); i * w - offset < size.width; i++) {
      final x = i * w - offset;
      if (axis.day(i).weekday == 7) canvas.drawRect(Rect.fromLTWH(x, 0, w, size.height), sunday);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    }
    canvas.drawLine(Offset(0, size.height), Offset(size.width, size.height), line);
    final x = axis.x(today) - offset;
    if (x >= 0 && x < size.width) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = ColorName.primary
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_Grid old) => old.axis != axis || old.offset != offset || old.today != today;
}
