import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../gen/colors.gen.dart';
import '../../app_text.dart';

/// C6 [4]: thẻ xem lại bảng nhập hoặc đề xuất, màn cung cấp nội dung và hành động xác nhận.
class AiResultCard extends StatelessWidget {
  const AiResultCard({
    super.key,
    required this.title,
    required this.child,
    this.action,
    this.badge,
    this.icon = Icons.task_alt_rounded,
  });

  final String title;
  final Widget child;
  final Widget? action;
  final Widget? badge;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    margin: EdgeInsets.symmetric(vertical: 8.h),
    padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
    decoration: BoxDecoration(
      color: ColorName.white,
      borderRadius: BorderRadius.circular(16.r),
      border: Border.all(color: ColorName.grayE8),
      boxShadow: [BoxShadow(color: ColorName.black.withValues(alpha: 0.05), blurRadius: 8, offset: const Offset(0, 2))],
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12.h,
      children: [
        Row(
          spacing: 8.w,
          children: [
            Icon(icon, color: ColorName.primary, size: 20.sp),
            Expanded(
              child: AppText(title, fontSize: 15, fontWeight: FontWeight.w600, height: 1.25, textAlign: TextAlign.left),
            ),
            // C6 [6]: nhãn được co lại (chữ to / màn hẹp) thay vì đẩy tràn hàng tiêu đề.
            if (badge case final b?) Flexible(child: b),
          ],
        ),
        child,
        ?action,
      ],
    ),
  );
}
