import 'package:flutter/material.dart';

/// C5 [5]: chuyển mượt từ khung xương sang widget thật (fade + co giãn 250 ms, không nhảy bố cục).
/// Đổi [child] (khác key / kiểu) là chạy chuyển cảnh.
class AiPendingSwitcher extends StatelessWidget {
  const AiPendingSwitcher({super.key, required this.child, this.duration = const Duration(milliseconds: 250)});
  final Widget child;
  final Duration duration;

  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration: duration,
    curve: Curves.easeOut,
    alignment: Alignment.topLeft,
    child: AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) =>
          Stack(alignment: Alignment.topLeft, fit: StackFit.passthrough, children: [...previous, ?current]),
      transitionBuilder: (child, anim) => FadeTransition(opacity: anim, child: child),
      child: child,
    ),
  );
}
