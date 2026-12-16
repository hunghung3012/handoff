import 'package:flutter/material.dart';

import '../theme/app_theme_wrapper.dart';
import '../theme/default_text_theme.dart';
import '../theme/text_theme_factory.dart';

/// Chép từ app cũ (context_x.dart): kiểu chữ theo theme + kích thước màn.
extension BuildContextX on BuildContext {
  /// Không nằm dưới [AppThemeInheritWidget] (vd. test dựng 1 màn) thì dùng bộ chữ mặc định.
  TextThemeFactory get textTheme => AppThemeInheritWidget.maybeOf(this)?.factory ?? _fallback;
  MediaQueryData get mediaQuery => MediaQuery.of(this);

  bool get isPhone => mediaQuery.size.shortestSide < 600;
  bool get isTablet => !isPhone;
}

final _fallback = DefaultTextTheme();
