import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'firebase_options.dart';

import 'src/app.dart';
import 'src/common/widgets/app_error_view.dart';
import 'src/core/config/app_config.dart';
import 'src/core/di/injector.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Widget dựng lỗi → ô thông báo dễ hiểu thay vì ô xám / trắng (common/widgets/app_error_view.dart).
  ErrorWidget.builder = AppErrorView.builder;
  if (AppConfig.authMode == 'firebase') {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  }
  await configureDependencies();
  runApp(const HandoffApp());
}
