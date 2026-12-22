import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../gen/colors.gen.dart';
import '../../app_text.dart';

/// C6 [4]: ghi chú hệ thống, tách khỏi lời của AI và người dùng.
class AiSystemNote extends StatelessWidget {
  const AiSystemNote({super.key, required this.text, this.icon = Icons.shield_outlined});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    margin: EdgeInsets.symmetric(vertical: 6.h),
    padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
    decoration: BoxDecoration(
      color: ColorName.primary.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(12.r),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16.sp, color: ColorName.primary),
        SizedBox(width: 8.w),
        Expanded(
          child: AppText(text, fontSize: 13, height: 1.35, textColor: ColorName.gray55, textAlign: TextAlign.left),
        ),
      ],
    ),
  );
}
