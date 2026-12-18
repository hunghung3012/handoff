import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../gen/colors.gen.dart';
import '../../gen/fonts.gen.dart';
import '../app_circle_button.dart';
import '../app_text.dart';

/// E7 [5]: thanh nhập chung cho chat AI và chat trực tiếp.
class ChatInputBar extends StatelessWidget {
  const ChatInputBar({
    super.key,
    required this.controller,
    required this.busy,
    required this.onSend,
    this.onAttach,
    this.hintText = 'Nhắn tin…',
    this.location,
    this.trailingExtra,
  });
  final TextEditingController controller;
  final bool busy;
  final VoidCallback onSend;
  final VoidCallback? onAttach;
  final String hintText;
  final String? location;
  final Widget? trailingExtra;

  @override
  Widget build(BuildContext context) {
    final canSend = !busy && controller.text.trim().isNotEmpty;
    return Container(
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: ColorName.whiteEE))),
      padding: EdgeInsets.symmetric(vertical: 8.h, horizontal: 12.w),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (location != null && location!.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(bottom: 8.h),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.location_on_outlined, size: 14.sp, color: ColorName.primary),
                  SizedBox(width: 4.w),
                  Flexible(
                    child: AppText(location, fontSize: 12, fontWeight: FontWeight.w500,
                        textColor: ColorName.gray55, textAlign: TextAlign.left, maxLines: 1),
                  ),
                ],
              ),
            ),
          Container(
            decoration: BoxDecoration(
              color: ColorName.grayF3,
              borderRadius: BorderRadius.circular(28.r),
              border: Border.all(color: ColorName.whiteEE),
            ),
            padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 4.h),
            child: Row(
              children: [
                if (onAttach != null) ...[
                  AppCircleButton(
                    key: const Key('attach'),
                    onTap: busy ? null : onAttach,
                    icon: Icon(Icons.attach_file_rounded, size: 20.sp, color: ColorName.gray77),
                    backgroundColor: ColorName.grayE8,
                  ),
                  SizedBox(width: 4.w),
                ],
                Expanded(
                  child: TextField(
                    key: const Key('chat-input'),
                    controller: controller,
                    maxLines: 4,
                    minLines: 1,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => canSend ? onSend() : null,
                    style: TextStyle(fontSize: 14.sp, color: ColorName.black07, fontFamily: FontFamily.roboto),
                    decoration: InputDecoration(
                      hintText: hintText,
                      hintStyle: TextStyle(fontSize: 14.sp, color: ColorName.grayAA, fontWeight: FontWeight.w400),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(vertical: 10.h, horizontal: 4.w),
                    ),
                  ),
                ),
                ?trailingExtra,
                SizedBox(width: 4.w),
                AppCircleButton(
                  key: const Key('send'),
                  onTap: canSend ? onSend : null,
                  icon: Icon(Icons.arrow_upward_rounded, size: 18.sp, color: canSend ? Colors.white : ColorName.gray99),
                  backgroundColor: canSend ? ColorName.primary : ColorName.grayE8,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
