import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../gen/colors.gen.dart';
import '../../app_text.dart';
import '../../chat/chat_avatar.dart';
import '../../chat/chat_typing.dart';

/// C6 [4]: chờ sự kiện đầu tiên hoặc chờ HTTP khi mất WebSocket.
class AiTypingIndicator extends StatelessWidget {
  const AiTypingIndicator({super.key, this.label});

  final String? label;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label ?? 'AI đang trả lời',
    excludeSemantics: true,
    child: Padding(
      padding: EdgeInsets.symmetric(vertical: 6.h),
      child: Row(
        spacing: 8.w,
        children: [
          const ChatAvatar.icon(Icons.auto_awesome, size: 28),
          const ChatDotsTyping(),
          if (label != null)
            Flexible(
              child: AppText(label, fontSize: 13, textColor: ColorName.gray55, textAlign: TextAlign.left),
            ),
        ],
      ),
    ),
  );
}
