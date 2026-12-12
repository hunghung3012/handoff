import 'package:flutter/material.dart';

import '../task/background_tasks.dart';

/// Thanh tiến trình mảnh màu chủ đạo ở trên cùng: hiện khi có tác vụ nền, chạy liên tục
/// (hoặc theo % nếu mọi tác vụ báo tiến độ), ẩn khi xong. Không nhận chạm.
class GlobalTopProgressBar extends StatelessWidget {
  const GlobalTopProgressBar({super.key, required this.tasks, this.height = 3});
  final BackgroundTasks tasks;
  final double height;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: tasks,
    builder: (context, _) => IgnorePointer(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: tasks.isBusy
            ? Semantics(
                key: const ValueKey('busy'),
                label: 'Đang xử lý: ${tasks.running.map((t) => t.label).join(', ')}',
                child: LinearProgressIndicator(
                  value: tasks.progress,
                  minHeight: height,
                  color: Theme.of(context).colorScheme.primary,
                  backgroundColor: Colors.transparent,
                ),
              )
            : const SizedBox.shrink(key: ValueKey('idle')),
      ),
    ),
  );
}
