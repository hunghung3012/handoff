import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:handoff_mobile/src/app.dart';
import 'package:handoff_mobile/src/core/di/injector.dart';
import 'package:handoff_mobile/src/core/session/session_cubit.dart';
import 'package:handoff_mobile/src/features/direct_chat/data/chat_socket.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_chat_realtime.dart';

/// Khởi động app thật (DI thật, AUTH_MODE=dev, không có gateway: request lỗi → màn lỗi / rỗng, không được crash).
Future<void> _boot(WidgetTester t, {SessionUser? user}) async {
  await getIt.reset();
  SharedPreferences.setMockInitialValues({});
  await configureDependencies();
  getIt
    ..unregister<ChatRealtime>()
    ..registerSingleton<ChatRealtime>(FakeChatRealtime());
  if (user != null) await getIt<SessionCubit>().signIn(user);
  await t.binding.setSurfaceSize(const Size(1000, 800));
  await t.pumpWidget(const HandoffApp());
  await t.pump(const Duration(milliseconds: 500));
}

void main() {
  testWidgets('chưa đăng nhập: vào /login, có màn đăng nhập (không trắng)', (t) async {
    await _boot(t);
    expect(find.textContaining('đăng nhập'), findsWidgets);
    expect(t.takeException(), isNull);
  });

  testWidgets('đã đăng nhập (thợ): trang chủ + đổi tab + mở dự án — không lỗi Hero trùng tag, không trắng', (t) async {
    await _boot(t, user: const SessionUser(uid: 'tho1', role: UserRole.contractor, dev: true));
    expect(find.text('Dự án'), findsWidgets);
    for (final tab in ['Khách hàng', 'Dự án']) {
      await t.tap(find.text(tab).last);
      await t.pump(const Duration(milliseconds: 400));
    }
    // ⚙ mở sheet cài đặt (hồ sơ, đăng xuất) như header app cũ.
    await t.tap(find.byKey(const Key('open-settings')));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('sign-out')), findsOneWidget);
    await t.tapAt(const Offset(10, 10));
    await t.pump(const Duration(milliseconds: 400));
    // Mở 1 dự án (route mới có hiệu ứng Hero): trước đây các nút "+" của các tab trùng tag → ném lỗi.
    GoRouter.of(t.element(find.byType(Scaffold).first)).push('/projects/p1?name=Thu');
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Thu'), findsOneWidget);
    expect(t.takeException(), isNull);
    // Phiên có hẹn giờ hết hạn (10 giờ): đóng cubit để huỷ hẹn giờ trước khi test kết thúc.
    await getIt<SessionCubit>().close();
  });
}
