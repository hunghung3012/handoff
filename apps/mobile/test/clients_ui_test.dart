import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/core/di/injector.dart';
import 'package:handoff_mobile/src/core/session/session_cubit.dart';
import 'package:handoff_mobile/src/features/direct_chat/presentation/chat_unread_cubit.dart';
import 'package:handoff_mobile/src/features/clients/presentation/clients_screen.dart';

import 'helpers/fake_api.dart';
import 'helpers/ui.dart';
import 'helpers/chat_fixtures.dart';

Object? _patched;
Object? _created;

Routes _routes() => {
  'GET /v1/clients': (_) => {
    'items': [
      {
        'id': 'c1',
        'name': 'Anh Nam chung cư',
        'phoneE164': '+84912345678',
        'address': '12 Trần Duy Hưng',
        'linkedUid': 'kh1',
        'selfName': 'Nguyễn Văn Nam',
      },
      {'id': 'c2', 'name': 'Chị Lan', 'emailLower': 'lan@x.vn'},
    ],
  },
  'POST /v1/clients': (b) {
    _created = b;
    return {'id': 'c3', 'name': (b! as Map)['name']};
  },
  'PATCH /v1/clients/c1': (b) {
    _patched = b;
    return {'id': 'c1', 'name': (b! as Map)['name']};
  },
  'POST /v1/chats/by-client/c1': (_) => chatSummary(),
  'GET /v1/chats': (_) => {'items': [chatSummary()]},
  'GET /v1/chats/ch1/messages?limit=30': (_) => {'items': <Object>[], 'hasMore': false},
};

void main() {
  testWidgets('E7: chạm thẻ khách mở chat', (t) async {
    await bootWithFakeApi(_routes());
    final unread = getIt<ChatUnreadCubit>();
    await unread.start('tho1');
    await t.pumpWidget(uiApp(const ClientsScreen()));
    await t.pumpAndSettle();
    expect(find.text('Tin mới'), findsOneWidget);
    expect(find.byType(Badge), findsOneWidget);
    await t.tap(find.byKey(const Key('client-c1')));
    await t.pumpAndSettle();
    expect(find.textContaining('Bắt đầu trò chuyện'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    unawaited(unread.stop());
    await t.pump();
    await getIt<SessionCubit>().close();
  });

  testWidgets('thẻ khách kiểu app cũ (SĐT, địa chỉ, tên khách tự đặt), thêm và sửa qua sheet', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1200));
    await bootWithFakeApi(_routes(), signIn: false);
    await t.pumpWidget(uiApp(const ClientsScreen()));
    await t.pumpAndSettle();
    expect(find.text('Anh Nam chung cư'), findsOneWidget);
    expect(find.text('0912 345 678'), findsOneWidget);
    expect(find.text('12 Trần Duy Hưng'), findsOneWidget);
    expect(find.text('Khách tự đặt: Nguyễn Văn Nam'), findsOneWidget);
    expect(find.text('Đã có app'), findsOneWidget);

    await t.tap(find.byKey(const Key('new-client')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('client-name')).first, 'Anh Bình');
    await t.enterText(find.byKey(const Key('client-phone')).first, '0901 111 222');
    await t.enterText(find.byKey(const Key('client-address')).first, 'Hà Đông');
    await t.ensureVisible(find.byKey(const Key('client-save')));
    await t.tap(find.byKey(const Key('client-save')));
    await t.pumpAndSettle();
    expect(_created, {'name': 'Anh Bình', 'phone': '0901 111 222', 'address': 'Hà Đông'});

    await t.tap(find.byKey(const Key('client-menu-c1')));
    await t.pumpAndSettle();
    await t.tap(find.text('Sửa'));
    await t.pumpAndSettle();
    expect(find.textContaining('Khách đã vào app'), findsOneWidget);
    await t.enterText(find.byKey(const Key('client-note')).first, 'Gọi sau 18h');
    await t.ensureVisible(find.byKey(const Key('client-save')));
    await t.tap(find.byKey(const Key('client-save')));
    await t.pumpAndSettle();
    expect(_patched, containsPair('note', 'Gọi sau 18h'));
    expect(_patched, containsPair('phone', '0912 345 678'));
  });
}
