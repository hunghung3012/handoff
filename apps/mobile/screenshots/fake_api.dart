// Chụp cả app (router thật, DI thật) với API giả.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:handoff_mobile/src/app.dart';
import 'package:handoff_mobile/src/core/di/injector.dart';
import 'package:handoff_mobile/src/core/session/session_cubit.dart';

import '../test/helpers/fake_api.dart';
import 'shot.dart';

export '../test/helpers/fake_api.dart' show Routes;

/// Khởi động app thật (đăng nhập ảo) với API giả, mở [location], chụp lại.
Future<void> shootApp(
  WidgetTester t,
  String name,
  Routes routes, {
  String location = '/',
  UserRole role = UserRole.contractor,
  Future<void> Function(WidgetTester t)? before,
}) async {
  await bootWithFakeApi(routes, role: role);
  await shoot(
    t,
    name,
    const HandoffApp(),
    wrap: false,
    before: (t) async {
      if (location != '/') {
        GoRouter.of(t.element(find.byType(Scaffold).first)).push(location);
        await settle(t);
      }
      if (before != null) await before(t);
    },
  );
  await getIt<SessionCubit>().close();
}
