import 'dart:async';

import 'package:flutter/material.dart';

import '../task/background_tasks.dart';

/// Báo kết quả tác vụ nền bằng SnackBar: xong (màu thường), lỗi (màu lỗi + nút "Thử lại").
/// Dùng [messengerKey] của MaterialApp để báo được cả khi người dùng đã chuyển màn.
class TaskFeedback extends StatefulWidget {
  const TaskFeedback({super.key, required this.tasks, required this.messengerKey, required this.child});
  final BackgroundTasks tasks;
  final GlobalKey<ScaffoldMessengerState> messengerKey;
  final Widget child;

  @override
  State<TaskFeedback> createState() => _TaskFeedbackState();
}

class _TaskFeedbackState extends State<TaskFeedback> {
  StreamSubscription<TaskOutcome>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.tasks.outcomes.listen(_show);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _show(TaskOutcome o) {
    final m = widget.messengerKey.currentState;
    if (m == null) return;
    final scheme = Theme.of(context).colorScheme;
    m.showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(o.ok ? Icons.check_circle_outline : Icons.error_outline, color: o.ok ? null : scheme.onError),
            const SizedBox(width: 8),
            Expanded(
              child: Text(o.message, style: o.ok ? null : TextStyle(color: scheme.onError)),
            ),
          ],
        ),
        backgroundColor: o.ok ? null : scheme.error,
        duration: Duration(seconds: o.ok ? 3 : 6),
        action: o.retry == null
            ? null
            : SnackBarAction(label: 'Thử lại', textColor: scheme.onError, onPressed: o.retry!),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
