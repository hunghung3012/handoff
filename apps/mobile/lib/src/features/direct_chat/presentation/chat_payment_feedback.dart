import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/session/session_cubit.dart';
import '../domain/direct_chat.dart';
import 'chat_unread_cubit.dart';

/// G4 [8]: báo tiền vào trên mọi màn hình qua cùng ScaffoldMessenger với TaskFeedback.
class ChatPaymentFeedback extends StatefulWidget {
  const ChatPaymentFeedback({super.key, required this.messengerKey, required this.router, required this.child});
  final GlobalKey<ScaffoldMessengerState> messengerKey;
  final GoRouter router;
  final Widget child;

  @override
  State<ChatPaymentFeedback> createState() => _ChatPaymentFeedbackState();
}

/// G4 [8]: nghe một lần theo phiên, kể cả khi đang mở chính cuộc chat nhận tiền.
class _ChatPaymentFeedbackState extends State<ChatPaymentFeedback> {
  final _chat = getIt<ChatUnreadCubit>();
  final _session = getIt<SessionCubit>();
  late final StreamSubscription<SessionState> _sessions;
  late final StreamSubscription<ChatPayment> _payments;

  @override
  void initState() {
    super.initState();
    _payments = _chat.payments.listen(_show);
    _sessions = _session.stream.listen((state) {
      if (state.user == null) widget.messengerKey.currentState?.clearSnackBars();
      unawaited(_chat.setSession(state.user?.uid));
    });
    unawaited(_chat.setSession(_session.state.user?.uid));
  }

  @override
  void dispose() {
    _payments.cancel();
    _sessions.cancel();
    unawaited(_chat.setSession(null));
    super.dispose();
  }

  /// G4 [8]: bấm bất kỳ chỗ nào trên thông báo để mở tab Phát sinh.
  void _show(ChatPayment payment) {
    final messenger = widget.messengerKey.currentState;
    final uid = _session.state.user?.uid;
    if (messenger == null || uid == null) return;
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 5),
        padding: EdgeInsets.zero,
        content: InkWell(
          onTap: () {
            messenger.hideCurrentSnackBar();
            if (mounted && _session.state.user?.uid == uid) widget.router.go(payment.projectLocation);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Text('Đã nhận ${vnd(payment.amountVnd)} cho ${payment.label} (${payment.projectName})'),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
