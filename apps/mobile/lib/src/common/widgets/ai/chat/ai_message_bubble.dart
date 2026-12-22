import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:intl/intl.dart';

import '../../../extension/theme_context_x.dart';
import '../../../gen/colors.gen.dart';
import '../../app_text.dart';
import '../../chat/chat_avatar.dart';
import '../../chat/chat_bubble.dart';
import '../ai_streaming_text.dart';

/// C6 [4]: tin có thể sao chép, thêm câu hỏi, ảnh hoặc nội dung đang chạy qua [children].
class AiMessageBubble extends StatelessWidget {
  const AiMessageBubble({super.key, this.fromUser = false, this.text = '', this.at, this.children = const []});

  final bool fromUser;
  final String text;
  final DateTime? at;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(vertical: 6.h),
    child: Row(
      mainAxisAlignment: fromUser ? MainAxisAlignment.end : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (!fromUser) ...[const ChatAvatar.icon(Icons.auto_awesome, size: 28), SizedBox(width: 8.w)],
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: fromUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              ChatBubble(
                mine: fromUser,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 10.h,
                  children: [
                    if (text.isNotEmpty)
                      SelectableText.rich(
                        fromUser ? TextSpan(text: text) : TextSpan(children: boldSpans(text)),
                        style: context.textTheme.regular.copyWith(
                          fontSize: 14.sp,
                          height: 1.35,
                          color: fromUser ? ColorName.white : ColorName.black07,
                        ),
                      ),
                    ...children,
                  ],
                ),
              ),
              if (at case final time?)
                AppText(
                  DateFormat('HH:mm').format(time.toLocal()),
                  fontSize: 11,
                  textColor: ColorName.gray77,
                  padding: EdgeInsets.only(top: 4.h, left: 4.w, right: 4.w),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
