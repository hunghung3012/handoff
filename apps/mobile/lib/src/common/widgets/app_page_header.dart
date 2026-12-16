import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../gen/colors.gen.dart';
import 'app_circle_button.dart';
import 'app_text.dart';

/// Thanh đầu trang kiểu app cũ (màn chat / hạng mục): nút ‹ tròn + tiêu đề, gạch dưới mảnh, nút phải tuỳ chọn.
class AppPageHeader extends StatelessWidget implements PreferredSizeWidget {
  const AppPageHeader({
    super.key,
    this.title,
    this.titleWidget,
    this.actions = const [],
    this.onBack,
    this.border = true,
  });

  final String? title;
  final Widget? titleWidget;
  final List<Widget> actions;
  final VoidCallback? onBack;
  final bool border;

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Container(
      padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 12.h),
      decoration: BoxDecoration(
        color: Colors.white,
        border: border ? const Border(bottom: BorderSide(color: ColorName.whiteEE)) : null,
      ),
      child: Row(
        children: [
          AppCircleButton(
            icon: Icon(Icons.arrow_back_ios_new_rounded, size: 16.sp, color: ColorName.black33),
            onTap: onBack ?? () => Navigator.of(context).maybePop(),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child:
                titleWidget ??
                AppText(
                  title,
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  textAlign: TextAlign.left,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
          ),
          ...actions,
        ],
      ),
    ),
  );
}

/// Mở 1 màn có sẵn (không có AppBar riêng) dưới thanh đầu trang kiểu app cũ.
Future<T?> pushWithHeader<T>(BuildContext context, String title, Widget body) => Navigator.of(context).push<T>(
  MaterialPageRoute(
    builder: (_) => Scaffold(
      backgroundColor: Colors.white,
      appBar: AppPageHeader(title: title),
      body: body,
    ),
  ),
);
