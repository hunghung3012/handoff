import 'package:flutter/material.dart';

import '../task/background_tasks.dart';
import 'global_top_progress_bar.dart';
import 'task_feedback.dart';

/// Lớp bọc mọi màn hình (đặt 1 lần ở MaterialApp.builder): thanh tiến trình trên cùng + báo kết quả tác vụ.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.tasks, required this.messengerKey, required this.child});
  final BackgroundTasks tasks;
  final GlobalKey<ScaffoldMessengerState> messengerKey;
  final Widget child;

  @override
  Widget build(BuildContext context) => TaskFeedback(
    tasks: tasks,
    messengerKey: messengerKey,
    child: Stack(
      children: [
        child,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(bottom: false, child: GlobalTopProgressBar(tasks: tasks)),
        ),
      ],
    ),
  );
}
