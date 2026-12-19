import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../gen/colors.gen.dart';

enum ChatSendState { sending, sent, failed }

/// E7: giờ dưới tin nhắn, 24 giờ (HH:mm), giống nhau cho tin của mình và của bên kia.
String chatClock(DateTime time) {
  final t = time.toLocal();
  return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

/// E7 [5]: giờ và trạng thái gửi dưới tin nhắn.
class ChatMessageStatus extends StatelessWidget {
  const ChatMessageStatus({super.key, required this.state, required this.time});
  final ChatSendState state;
  final DateTime time;

  @override
  Widget build(BuildContext context) {
    final label = chatClock(time);
    final color = state == ChatSendState.failed ? Colors.red : ColorName.gray99;
    final icon = switch (state) {
      ChatSendState.sending => Icons.schedule,
      ChatSendState.sent => Icons.check,
      ChatSendState.failed => Icons.warning_amber_rounded,
    };
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(label, style: TextStyle(fontSize: 11.sp, color: color)),
      SizedBox(width: 3.w),
      Icon(icon, size: 13.sp, color: color),
    ]);
  }
}
