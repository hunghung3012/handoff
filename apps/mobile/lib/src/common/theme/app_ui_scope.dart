import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import 'app_theme.dart';
import 'app_theme_wrapper.dart';

/// Gốc giao diện kiểu app cũ: ScreenUtil (khung thiết kế 393×852 như app cũ) + theme + bộ chữ.
/// App dùng ở `app.dart`; test dựng màn lẻ cũng bọc bằng widget này.
class AppUiScope extends StatelessWidget {
  const AppUiScope({super.key, required this.builder});

  final Widget Function(BuildContext context, ThemeData theme) builder;

  static const designSize = Size(393, 852);

  @override
  Widget build(BuildContext context) => ScreenUtilInit(
    designSize: designSize,
    minTextAdapt: true,
    splitScreenMode: true,
    builder: (context, _) => AppThemeWrapper(appTheme: AppTheme.create(), builder: builder),
  );
}
