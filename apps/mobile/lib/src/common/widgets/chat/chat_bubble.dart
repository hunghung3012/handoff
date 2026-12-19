import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../gen/colors.gen.dart';

/// E7 [5]: bong bóng dùng chung cho tin gửi và tin nhận.
class ChatBubble extends StatelessWidget {
  const ChatBubble({super.key, required this.mine, required this.child, this.tail = true, this.padding, this.color});
  final bool mine;
  final Widget child;
  final bool tail;
  final EdgeInsets? padding;
  final Color? color;

  @override
  Widget build(BuildContext context) => Container(
    constraints: BoxConstraints(maxWidth: 0.72.sw),
    padding: padding ?? EdgeInsets.symmetric(horizontal: 14.w, vertical: 10.h),
    decoration: BoxDecoration(
      color: color ?? (mine ? ColorName.primary : ColorName.grayF3),
      borderRadius: BorderRadius.only(
        topLeft: Radius.circular(18.r),
        topRight: Radius.circular(18.r),
        bottomLeft: Radius.circular(tail && !mine ? 4.r : 18.r),
        bottomRight: Radius.circular(tail && mine ? 4.r : 18.r),
      ),
      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 6, offset: const Offset(0, 2))],
    ),
    child: DefaultTextStyle.merge(style: TextStyle(color: mine ? Colors.white : ColorName.black07), child: child),
  );
}
