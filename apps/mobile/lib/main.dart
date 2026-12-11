import 'package:flutter/material.dart';

import 'src/app.dart';
import 'src/core/di/injector.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await configureDependencies();
  runApp(const HandoffApp());
}
