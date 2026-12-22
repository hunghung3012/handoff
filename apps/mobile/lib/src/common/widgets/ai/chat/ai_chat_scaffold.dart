import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../gen/colors.gen.dart';
import '../../app_page_header.dart';
import '../../app_text.dart';
import '../../chat/chat_avatar.dart';

/// C6 [4]: khung chat C5/C6. Màn tự dựng danh sách cuộn trong [body] và các nút [actions].
class AiChatScaffold extends StatelessWidget {
  const AiChatScaffold({
    super.key,
    required this.title,
    required this.body,
    this.subtitle,
    this.actions = const [],
    this.onBack,
    this.composer,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final VoidCallback? onBack;
  final Widget body;
  final Widget? composer;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: ColorName.white,
    appBar: AppPageHeader(
      onBack: onBack,
      actions: actions,
      titleWidget: Row(
        children: [
          const ChatAvatar.icon(Icons.auto_awesome, size: 34),
          SizedBox(width: 10.w),
          Expanded(
            // Thanh đầu cao cố định 64: chiều ngang giữ đúng bề rộng (tên dài thì "…"); chữ phóng to (ScreenUtil /
            // cỡ chữ máy) mà cao quá thì thu nhỏ cả khối thay vì tràn.
            child: LayoutBuilder(
              builder: (_, box) => FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: box.maxWidth,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2.h,
                    children: [
                      AppText(
                        title,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.left,
                      ),
                      if (subtitle != null)
                        AppText(
                          subtitle,
                          fontSize: 12,
                          textColor: ColorName.gray55,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.left,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
    body: SafeArea(
      top: false,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 760.w),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: body),
              ?composer,
            ],
          ),
        ),
      ),
    ),
  );
}
