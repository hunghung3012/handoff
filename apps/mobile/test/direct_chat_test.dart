import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/core/di/injector.dart';
import 'package:handoff_mobile/src/core/session/session_cubit.dart';
import 'package:handoff_mobile/src/features/direct_chat/data/chat_socket.dart';
import 'package:handoff_mobile/src/features/direct_chat/data/direct_chat_repository.dart';
import 'package:handoff_mobile/src/features/direct_chat/domain/direct_chat.dart';
import 'package:handoff_mobile/src/features/direct_chat/presentation/direct_chat_cubit.dart';
import 'package:handoff_mobile/src/features/direct_chat/presentation/direct_chat_screen.dart';

import 'helpers/chat_fixtures.dart';
import 'helpers/fake_api.dart';
import 'helpers/fake_chat_realtime.dart';
import 'helpers/ui.dart';

void main() {
  testWidgets('E7: lịch sử, tin gửi lại, tin đến trùng, đang gõ và đã xem', (
    t,
  ) async {
    Map<String, dynamic>? sent;
    final routes = <String, Object? Function(Object?)>{
      'GET /v1/chats/ch1/messages?limit=30': (_) => {
        'items': [chatMessage(1), chatMessage(2)],
        'hasMore': false,
      },
      'POST /v1/chats/ch1/read': (_) => {'lastReadSeq': 2},
    };
    await bootWithFakeApi(routes);
    final realtime = getIt<ChatRealtime>() as FakeChatRealtime;
    await realtime.start();
    final chat = DirectChatSummary.fromJson(chatSummary(hasAccount: false));
    final cubit = DirectChatCubit(
      getIt<DirectChatRepository>(),
      realtime,
      chat,
      'tho1',
    );
    await t.pumpWidget(
      uiApp(
        BlocProvider.value(
          value: cubit,
          child: DirectChatScreen(chat: chat, uid: 'tho1'),
        ),
      ),
    );
    await cubit.open();
    await t.pump();
    expect(find.text('Tin 1'), findsOneWidget);
    expect(find.text('Tin 2'), findsOneWidget);
    expect(find.textContaining('Khách chưa vào app'), findsOneWidget);
    await t.enterText(find.byKey(const Key('chat-input')), 'Xin chào');
    await t.pump();
    await t.tap(find.byKey(const Key('send')));
    await t.pump();
    expect(cubit.state.messages.last.state, DirectSendState.failed);
    routes['POST /v1/chats/ch1/messages'] = (body) {
      sent = body as Map<String, dynamic>;
      return chatMessage(
        3,
        sender: 'tho1',
        text: sent!['text'] as String,
        clientMsgId: sent!['clientMsgId'] as String,
      );
    };
    await cubit.retry(cubit.state.messages.last);
    expect(cubit.state.messages.last.state, DirectSendState.sent);
    realtime.emit({
      'type': 'message.new',
      'conversationId': 'ch1',
      'message': chatMessage(
        3,
        sender: 'tho1',
        clientMsgId: sent!['clientMsgId'] as String,
      ),
    });
    realtime.emit({'type': 'typing', 'conversationId': 'ch1', 'uid': 'kh1'});
    await t.pump();
    expect(cubit.state.messages.where((m) => m.seq == 3), hasLength(1));
    expect(cubit.state.typing, isTrue);
    realtime.emit({
      'type': 'message.new',
      'conversationId': 'ch1',
      'message': chatMessage(4),
    });
    realtime.emit({
      'type': 'conversation.read',
      'conversationId': 'ch1',
      'uid': 'kh1',
      'lastReadSeq': 3,
    });
    await t.pump();
    expect(cubit.state.typing, isFalse);
    expect(cubit.state.peerRead, 3);
    await t.pump(const Duration(seconds: 1));
    await t.pumpWidget(const SizedBox());
    unawaited(cubit.close());
    await t.pump();
    await realtime.stop();
    await getIt<SessionCubit>().close();
  });
}
