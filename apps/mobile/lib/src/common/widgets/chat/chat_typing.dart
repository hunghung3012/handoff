import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:shimmer/shimmer.dart' as sh;

import '../../gen/colors.gen.dart';
import 'chat_avatar.dart';

/// E7 [5]: trạng thái chờ phản hồi AI và đang gõ của người chat.
class ChatShimmerTyping extends StatelessWidget {
  const ChatShimmerTyping({super.key});

  @override
  Widget build(BuildContext context) {
    Widget line(double w) => Container(
      width: w,
      height: 12.h,
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6.r)),
    );
    return Padding(
      key: const Key('typing'),
      padding: EdgeInsets.only(bottom: 16.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const ChatAvatar.icon(Icons.home_work_rounded, size: 30),
          SizedBox(height: 10.h),
          sh.Shimmer.fromColors(
            baseColor: const Color(0xFFEEEEEE),
            highlightColor: const Color(0xFFFAFAFA),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                line(0.65.sw),
                SizedBox(height: 8.h),
                line(0.50.sw),
                SizedBox(height: 8.h),
                Row(children: [line(0.28.sw), SizedBox(width: 8.w), line(0.20.sw)]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ChatDotsTyping extends StatefulWidget {
  const ChatDotsTyping({super.key});
  @override
  State<ChatDotsTyping> createState() => _ChatDotsTypingState();
}

class _ChatDotsTypingState extends State<ChatDotsTyping> with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat();
  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DecoratedBox(
    key: const Key('dots-typing'),
    decoration: BoxDecoration(color: ColorName.grayF3, borderRadius: BorderRadius.circular(18.r)),
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
      child: AnimatedBuilder(
        animation: _animation,
        builder: (_, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Transform.translate(
                offset: Offset(0, -4.h * math.max(0.0, math.sin((_animation.value - i / 6) * 2 * math.pi))),
                child: Container(
                  margin: EdgeInsets.symmetric(horizontal: 2.w),
                  width: 6.w,
                  height: 6.w,
                  decoration: const BoxDecoration(color: ColorName.gray77, shape: BoxShape.circle),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
