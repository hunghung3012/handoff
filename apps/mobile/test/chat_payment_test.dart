import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/app.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/core/di/injector.dart';
import 'package:handoff_mobile/src/core/maps/maps.dart';
import 'package:handoff_mobile/src/core/session/session_cubit.dart';
import 'package:handoff_mobile/src/features/change_orders/change_orders_tab.dart';
import 'package:handoff_mobile/src/features/direct_chat/data/chat_socket.dart';
import 'package:handoff_mobile/src/features/direct_chat/domain/direct_chat.dart';
import 'package:handoff_mobile/src/features/direct_chat/presentation/chat_payment_card.dart';
import 'package:handoff_mobile/src/features/direct_chat/presentation/chat_unread_cubit.dart';
import 'package:handoff_mobile/src/features/direct_chat/presentation/direct_chat_screen.dart';

import 'helpers/cash_location.dart';
import 'helpers/chat_fixtures.dart';
import 'helpers/fake_api.dart';
import 'helpers/fake_chat_realtime.dart';

/// G4 [8]: hai lần nhận tiền của cùng phát sinh, chỉ lần thứ hai đủ để tải biên nhận.
ChatJson _payment(int seq, {bool cash = false}) => {
  ...chatMessage(seq, sender: 'system', text: 'Thông báo thanh toán'),
  'senderRole': 'system',
  'system': {
    'type': 'payment',
    'projectId': 'p1',
    'projectName': 'Nhà phố',
    'label': 'Phát sinh #2',
    'title': 'Vận chuyển',
    'method': cash ? 'cash' : 'transfer',
    'amountVnd': cash ? 500000 : 1500000,
    'receivedVnd': cash ? 2000000 : 1500000,
    'totalVnd': 2000000,
    'remainingVnd': cash ? 0 : 500000,
    'status': cash ? 'paid' : 'partial',
    'requestId': 'req1',
    'code': 'HD123',
    'transactionAt': '2026-12-22T05:30:00Z',
    if (cash) ...{
      'note': 'Nhận tại công trình',
      'location': {'lat': 21.028, 'lng': 105.834, 'addressText': '12 Tràng Tiền, Hà Nội'},
    } else ...{'gateway': 'MB', 'referenceCode': 'FT123'},
  },
};

/// G4 [8]: mở tab Phát sinh thật nhưng không mở kết nối SSE tới gateway.
class _Orders extends ChangeOrdersRepository {
  _Orders(super.api);
  @override
  Stream<ChatJson> paymentEvents(String projectId) => const Stream.empty();
}

/// G4 [8]: gắn socket giả vào app thật để kiểm tra cả điều hướng và vòng đời phiên.
Future<FakeChatRealtime> _boot(
  WidgetTester t, {
  UserRole role = UserRole.contractor,
  List<ChatJson> history = const [],
}) async {
  t.view.physicalSize = const Size(393, 852);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final api = await bootWithFakeApi({
    '/v1/chats': (_) => {
      'items': [chatSummary(unread: 0)],
    },
    '/v1/chats/ch1': (_) => chatSummary(unread: 0),
    '/v1/chats/ch1/messages?limit=30': (_) => {'items': history, 'hasMore': false},
    'POST /v1/chats/ch1/read': (body) => {'lastReadSeq': (body as ChatJson)['seq']},
    '/v1/projects': (_) => {'items': []},
    '/v1/projects/p1': (_) => {'id': 'p1', 'name': 'Nhà phố', 'status': 'contracted'},
    '/v1/projects/p1/change-orders': (_) => {'items': []},
  }, role: role);
  getIt
    ..unregister<ChangeOrdersRepository>()
    ..registerSingleton<ChangeOrdersRepository>(_Orders(api));
  await t.pumpWidget(const HandoffApp());
  await t.pumpAndSettle();
  return getIt<ChatRealtime>() as FakeChatRealtime;
}

Future<void> _openChat(WidgetTester t) async {
  unawaited(openDirectChat(t.element(find.byType(Scaffold).first), conversationId: 'ch1'));
  await t.pumpAndSettle();
}

void main() {
  const header = 'Đã nhận 1.500.000 đ · Phát sinh #2';
  const toast = 'Đã nhận 1.500.000 đ cho Phát sinh #2 (Nhà phố)';

  testWidgets('G4 [8], [3]: xổ tin xem địa điểm, mở lại chat thì đóng và không báo lại lịch sử', (t) async {
    await _boot(t, history: [_payment(1), _payment(2, cash: true)]);
    useOfflineMap();
    await _openChat(t);
    expect(find.byType(ChatPaymentCard), findsNWidgets(2));
    expect(find.byType(ChatBubble), findsNothing);
    expect(find.text(toast), findsNothing);
    expect(find.text('Nhà phố · 12:30 22/12/2026'), findsNWidgets(2));
    expect(find.text('Xem phát sinh'), findsNothing);
    expect(find.textContaining('12 Tràng Tiền'), findsNothing);
    await t.tap(find.text(header));
    await t.pumpAndSettle();
    expect(find.text('Chuyển khoản'), findsOneWidget);
    expect(find.text('Ngân hàng MB'), findsOneWidget);
    expect(find.text('Mã giao dịch FT123'), findsOneWidget);
    expect(find.text('Đã nhận 1.500.000 đ / 2.000.000 đ'), findsOneWidget);
    expect(find.text('Còn thiếu 500.000 đ'), findsOneWidget);
    expect(find.text('Tải biên nhận'), findsNothing);
    await t.tap(find.text(header));
    await t.pumpAndSettle();
    expect(find.text('Chuyển khoản'), findsNothing);
    await t.tap(find.text('Đã nhận 500.000 đ · Phát sinh #2'));
    await t.pumpAndSettle();
    expect(find.text('Tiền mặt'), findsOneWidget);
    expect(find.text('Nhận tại công trình'), findsOneWidget);
    await checkCashLocation(t, const Place(point: GeoPoint(21.028, 105.834), addressText: '12 Tràng Tiền, Hà Nội'));
    expect(find.text('Đã thanh toán đủ'), findsOneWidget);
    expect(find.text('Tải biên nhận'), findsOneWidget);
    Navigator.of(t.element(find.byType(DirectChatScreen))).pop();
    await t.pumpAndSettle();
    await _openChat(t);
    expect(find.text('Xem phát sinh'), findsNothing);
    await t.tap(find.text(header));
    await t.pumpAndSettle();
    await t.tap(find.text('Xem phát sinh'));
    await t.pumpAndSettle();
    expect(find.text('Chưa có phát sinh'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await getIt<SessionCubit>().close();
  });

  testWidgets('G4 [8]: đang chat vẫn nhận toast và bấm mở dự án không ngắt socket', (t) async {
    final socket = await _boot(t, role: UserRole.client);
    await _openChat(t);
    void send(ChatJson message) => socket.emit({'type': 'message.new', 'conversationId': 'ch1', 'message': message});
    send(chatMessage(3, sender: 'tho1'));
    await t.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    send(_payment(4));
    await t.pumpAndSettle();
    expect(find.text(header), findsOneWidget);
    expect(find.text(toast), findsOneWidget);
    expect(getIt<ChatUnreadCubit>().state.total, 2);
    await t.longPress(find.text(header));
    await t.pumpAndSettle();
    expect(find.text('Sao chép'), findsNothing);
    await t.tap(find.text(toast));
    await t.pumpAndSettle();
    expect(find.text('Chưa có phát sinh'), findsOneWidget);
    expect(socket.starts, 1);
    expect(socket.isConnected, isTrue);
    send(_payment(5, cash: true));
    await t.pumpAndSettle();
    expect(find.text('Đã nhận 500.000 đ cho Phát sinh #2 (Nhà phố)'), findsOneWidget);
    await getIt<SessionCubit>().signOut();
    await t.pumpAndSettle();
    expect(socket.isConnected, isFalse);
    expect(find.byType(SnackBar), findsNothing);
    await t.pumpWidget(const SizedBox());
    await getIt<SessionCubit>().close();
  });

  testWidgets('G4 [8]: thợ nhận toast 5 giây, socket gửi trùng vẫn chỉ báo một lần', (t) async {
    final socket = await _boot(t);
    final event = {'type': 'message.new', 'conversationId': 'ch1', 'message': _payment(3)};
    socket.emit(event);
    socket.emit(event);
    await t.pumpAndSettle();
    expect(getIt<ChatUnreadCubit>().state.total, 1);
    await t.pump(const Duration(seconds: 4));
    expect(find.text(toast), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(find.text(toast), findsNothing);
    socket.emit({
      'type': 'message.new',
      'conversationId': 'new-chat',
      'message': {..._payment(1), 'conversationId': 'new-chat'},
    });
    await t.pumpAndSettle();
    expect(find.text(toast), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await getIt<SessionCubit>().close();
  });
}
