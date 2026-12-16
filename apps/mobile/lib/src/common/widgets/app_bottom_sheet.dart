import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../gen/colors.gen.dart';
import 'app_circle_button.dart';
import 'app_text.dart';

/// Khung bottom sheet của app cũ: nền trắng bo 20, thanh kéo, nút ✕ tròn + tiêu đề giữa (+ nút phải tuỳ chọn).
class AppBottomSheet extends StatelessWidget {
  const AppBottomSheet({super.key, required this.title, required this.child, this.trailing});

  final String title;
  final Widget child;
  final Widget? trailing;

  /// Mở sheet kiểu app cũ (nền trong suốt, cao theo nội dung, đẩy lên khi có bàn phím).
  static Future<T?> show<T>(BuildContext context, {required WidgetBuilder builder}) => showModalBottomSheet<T>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: builder,
      );

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.9),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(height: 8.h),
            Container(
              width: 40.w,
              height: 4.h,
              decoration: BoxDecoration(color: ColorName.whiteEE, borderRadius: BorderRadius.circular(2.r)),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
              child: Row(
                children: [
                  AppCircleButton(
                    icon: Icon(Icons.close, size: 18.sp, color: ColorName.gray55),
                    onTap: () => Navigator.pop(context),
                    margin: EdgeInsets.symmetric(horizontal: 3.w),
                    padding: 9.w,
                  ),
                  Expanded(child: Center(child: AppText(title, fontSize: 18, fontWeight: FontWeight.w700))),
                  trailing ?? SizedBox(width: 42.w),
                ],
              ),
            ),
            Divider(height: 1, color: ColorName.grayF0),
            Flexible(child: child),
            SizedBox(height: MediaQuery.of(context).padding.bottom + 16.h),
          ],
        ),
      );
}
