part of 'schedule_chart.dart';

enum _Part { body, start, end }

/// F1 [9]: giữ mốc nhấc thanh trong toạ độ nội dung, kể cả phần cuộn ở mép.
class _Drag {
  _Drag(this.original, this.part, this.anchor, this.rowY) : current = original;
  final double rowY;
  final ScheduleTask original;
  final _Part part;
  final double anchor;
  double pointer = 0;
  int direction = 0;
  ScheduleTask current;
}

String _short(DateTime d) => '${d.day}/${d.month}';

/// F1 [9]: nhấn giữ thân mới dời. Chỉ hai tay nắm nhận kéo ngang ngay.
extension _ScheduleDrag on _ScheduleChartState {
  Widget _handle(ScheduleTask task, _Part part, double edge) {
    final left = part == _Part.start;
    const size = ScheduleGeometry.minTouch;
    return Positioned(
      left: edge - (left ? size : 0),
      top: 0,
      bottom: 0,
      width: size,
      child: GestureDetector(
        key: Key('handle-${part.name}-${task.ref}'),
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onHorizontalDragStart: (d) => _begin(task, part, d.globalPosition),
        onHorizontalDragUpdate: (d) => _move(d.globalPosition.dx),
        onHorizontalDragEnd: (_) => _finish(),
        onHorizontalDragCancel: () => _cancel(part),
        child: Align(
          alignment: left ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 16,
            height: 32,
            decoration: BoxDecoration(color: ColorName.black33, borderRadius: BorderRadius.circular(6)),
            child: Icon(
              left ? Icons.chevron_left : Icons.chevron_right,
              size: 16,
              color: Colors.white,
              semanticLabel: left ? 'Kéo ngày bắt đầu' : 'Kéo ngày kết thúc',
            ),
          ),
        ),
      ),
    );
  }

  void _begin(ScheduleTask task, _Part part, Offset position) {
    if (_drag != null || _pending != null) return;
    HapticFeedback.lightImpact();
    _refreshDrag(() {
      _selection = task.ref;
      final box = context.findRenderObject()! as RenderBox;
      _drag = _Drag(task, part, position.dx + _scroll.offset, box.globalToLocal(position).dy);
    });
  }

  void _move(double x) {
    if (_drag == null) return;
    _place(x);
    final box = context.findRenderObject()! as RenderBox;
    final local = box.globalToLocal(Offset(x, 0)).dx;
    final direction = local < _names + 24
        ? -1
        : local > box.size.width - 24
        ? 1
        : 0;
    final drag = _drag!;
    drag.pointer = x;
    if (direction == drag.direction) return;
    drag.direction = direction;
    _auto?.cancel();
    if (direction == 0) return;
    _auto = Timer.periodic(const Duration(milliseconds: 40), (timer) {
      if (!mounted || !_scroll.hasClients || _drag == null) {
        timer.cancel();
        return;
      }
      final next = (_scroll.offset + direction * 8).clamp(0.0, _scroll.position.maxScrollExtent);
      if (next == _scroll.offset) {
        timer.cancel();
        return;
      }
      _scroll.jumpTo(next);
      _place(drag.pointer);
    });
  }

  void _place(double x) {
    final drag = _drag!;
    final delta = Duration(days: _axis.snap(x + _scroll.offset - drag.anchor));
    final t = drag.original;
    var start = drag.part == _Part.end ? t.firstDay : t.firstDay.add(delta);
    var end = drag.part == _Part.start ? t.lastDay : t.lastDay.add(delta);
    if (start.isAfter(end)) {
      if (drag.part == _Part.start) {
        start = end;
      } else {
        end = start;
      }
    }
    if (start.year < 1 || end.year > 9999) return;
    _refreshDrag(() => drag.current = t.reschedule(first: start, last: end));
  }

  void _cancel(_Part part) {
    if (_drag?.part != part) return;
    _auto?.cancel();
    _refreshDrag(() => _drag = null);
  }

  Future<void> _finish() async {
    final drag = _drag;
    if (drag == null) return;
    _auto?.cancel();
    await _apply(drag.original, drag.current);
  }

  Future<void> _apply(ScheduleTask before, ScheduleTask after) async {
    try {
      if (before.start == after.start && before.end == after.end && before.workers == after.workers) return;
      final following = shiftFollowing(widget.tasks, before.ref, after.lastDay, widget.workSunday);
      bool? all = false;
      if (following.isNotEmpty) {
        all = await showDialog<bool>(
          context: context,
          builder: (dialog) => CupertinoAlertDialog(
            title: Text('Dời luôn ${following.length} việc sau?'),
            actions: [
              CupertinoDialogAction(onPressed: () => Navigator.pop(dialog, true), child: const Text('Dời cả')),
              CupertinoDialogAction(onPressed: () => Navigator.pop(dialog, false), child: const Text('Chỉ việc này')),
              CupertinoDialogAction(onPressed: () => Navigator.pop(dialog), child: const Text('Huỷ')),
            ],
          ),
        );
      }
      if (!mounted || all == null || !widget.tasks.contains(before)) return;
      final edit = ScheduleEdit(before, after, all ? following : {});
      _refreshDrag(() {
        _drag = null;
        _pending = edit.apply(widget.tasks);
      });
      await widget.onEdit!(edit);
    } on ArgumentError {
      if (mounted) context.toast('Không thể dời việc ngoài phạm vi lịch.');
    } finally {
      if (mounted) {
        _refreshDrag(() {
          _pending = null;
          _drag = null;
        });
      }
    }
  }

  Future<void> _editDates(ScheduleTask task) async {
    final input = await TaskForm(task: task, workers: task.workers, sunday: widget.workSunday).show(context);
    if (!mounted || input == null) return;
    var end = input.last;
    final calculate = widget.recalculateDraft;
    if (calculate != null &&
        task.kind == 'line' &&
        input.workers != task.workers &&
        input.first == task.firstDay &&
        input.last == task.lastDay) {
      final result = await calculate(task, input.workers);
      if (!mounted || result == null) return;
      end = result;
    }
    await _apply(task, task.reschedule(first: input.first, last: end, team: input.workers));
  }

  Widget _dragLabel(ScheduleTask task) {
    final wait = task.dayKind == 'wait';
    return Container(
      key: const Key('drag-label'),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(color: ColorName.black33, borderRadius: BorderRadius.circular(12)),
      child: AppText(
        '${_short(task.firstDay)} đến ${_short(task.lastDay)} · ${task.durationDays(widget.workSunday)} ${wait ? 'ngày chờ' : 'ngày làm'}',
        fontSize: 13,
        maxLines: 1,
        enableAutoResize: true,
        textColor: Colors.white,
      ),
    );
  }

  Widget _actions(ScheduleTask task) => Container(
    color: ColorName.grayF3,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppText(
          '${task.name} · ${_short(task.firstDay)} đến ${_short(task.lastDay)}',
          fontSize: 13,
          textAlign: TextAlign.left,
          padding: const EdgeInsets.only(top: 6),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton(onPressed: () => widget.onTask(task), child: const Text('Chi tiết')),
            TextButton(onPressed: () => _editDates(task), child: const Text('Sửa ngày')),
            if (task.kind == 'free' && widget.onDelete != null)
              IconButton(
                tooltip: 'Xoá việc',
                onPressed: () => widget.onDelete!(task),
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
      ],
    ),
  );
}
