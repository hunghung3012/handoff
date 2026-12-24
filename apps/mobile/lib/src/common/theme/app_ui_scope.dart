import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import 'app_theme.dart';
import 'app_theme_wrapper.dart';

/// Gốc giao diện kiểu app cũ: ScreenUtil (khung thiết kế 393×852 như app cũ) + theme + bộ chữ.
/// App dùng ở `app.dart`; test dựng màn lẻ cũng bọc bằng widget này.
///
/// App cũ chỉ chạy điện thoại: `.w/.sp` phóng theo bề ngang màn. Trên web / máy tính bảng màn rộng gấp 3–5 lần
/// điện thoại nên chữ và nút to quá cỡ; vì vậy tỉ lệ phóng bị chặn ở [maxScale] (khung thiết kế nới theo màn thật).
class AppUiScope extends StatelessWidget {
  const AppUiScope({super.key, required this.builder});

  final Widget Function(BuildContext context, ThemeData theme) builder;

  static const locale = Locale('vi', 'VN');
  static const supportedLocales = [locale];
  static const localizationsDelegates = GlobalMaterialLocalizations.delegates;

  static const designSize = Size(393, 852);

  /// Phóng tối đa so với điện thoại thiết kế (điện thoại to vẫn phóng như app cũ).
  static const maxScale = 1.15;

  /// Khung thiết kế cho màn [screen]: giữ 393×852, chỉ nới ra khi màn lớn hơn [maxScale] lần.
  static Size designFor(Size screen) =>
      Size(math.max(designSize.width, screen.width / maxScale), math.max(designSize.height, screen.height / maxScale));

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => ScreenUtilInit(
      designSize: box.hasBoundedWidth && box.hasBoundedHeight ? designFor(box.biggest) : designSize,
      minTextAdapt: true,
      splitScreenMode: true,
      builder: (context, _) => AppThemeWrapper(appTheme: AppTheme.create(), builder: builder),
    ),
  );
}
