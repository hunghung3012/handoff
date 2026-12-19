import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/core/di/injector.dart';
import 'package:handoff_mobile/src/core/session/session_cubit.dart';
import 'package:handoff_mobile/src/features/direct_chat/presentation/chat_unread_cubit.dart';
import 'package:handoff_mobile/src/features/direct_chat/presentation/direct_chats_screen.dart';

import 'helpers/chat_fixtures.dart';
import 'helpers/fake_api.dart';
import 'helpers/ui.dart';

void main() {
  testWidgets('E7: khách xem danh sách chưa đọc và mở cuộc chat', (t) async {
    final summary = chatSummary();
    summary['peer'] = {'name': 'Đội xây', 'hasAccount': true};
    await bootWithFakeApi({
      'GET /v1/chats': (_) => {
        'items': [summary],
      },
      'GET /v1/chats/ch1': (_) => summary,
      'GET /v1/chats/ch1/messages?limit=30': (_) => {
        'items': <Object>[],
        'hasMore': false,
      },
    }, role: UserRole.client);
    final unread = getIt<ChatUnreadCubit>();
    await unread.start('kh1');
    await t.pumpWidget(uiApp(const DirectChatsScreen()));
    await t.pumpAndSettle();
    expect(find.text('Đội xây'), findsOneWidget);
    expect(find.text('Nhà phố'), findsOneWidget);
    expect(find.text('Tin mới'), findsOneWidget);
    expect(unread.state.total, 1);
    await t.tap(find.byKey(const Key('direct-chat-ch1')));
    await t.pumpAndSettle();
    expect(find.textContaining('Bắt đầu trò chuyện'), findsOneWidget);
    Navigator.of(t.element(find.textContaining('Bắt đầu trò chuyện'))).pop();
    await t.pumpAndSettle();
    unawaited(unread.stop());
    await t.pump();
    await getIt<SessionCubit>().close();
  });

  testWidgets('E7: danh sách trống', (t) async {
    await bootWithFakeApi({
      'GET /v1/chats': (_) => {'items': <Object>[]},
    }, role: UserRole.client);
    await t.pumpWidget(uiApp(const DirectChatsScreen()));
    await t.pumpAndSettle();
    expect(find.text('Chưa có tin nhắn'), findsOneWidget);
    await getIt<SessionCubit>().close();
  });
}
