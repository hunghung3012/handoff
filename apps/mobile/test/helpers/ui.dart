import 'package:flutter/material.dart';
import 'package:handoff_mobile/src/common/common.dart';

/// Dựng 1 màn trong khung giao diện thật (ScreenUtil + theme app cũ) để test.
Widget uiApp(Widget home) => AppUiScope(
  builder: (_, theme) => MaterialApp(
    locale: AppUiScope.locale,
    supportedLocales: AppUiScope.supportedLocales,
    localizationsDelegates: AppUiScope.localizationsDelegates,
    theme: theme,
    home: home,
  ),
);
