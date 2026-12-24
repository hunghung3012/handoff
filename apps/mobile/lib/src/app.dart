import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import 'common/common.dart';
import 'core/di/injector.dart';
import 'core/router/app_router.dart';
import 'core/session/session_cubit.dart';
import 'features/direct_chat/presentation/chat_payment_feedback.dart';

class HandoffApp extends StatefulWidget {
  const HandoffApp({super.key});

  /// SnackBar báo kết quả tác vụ nền hiện được ở bất kỳ màn nào.
  static final messengerKey = GlobalKey<ScaffoldMessengerState>();

  @override
  State<HandoffApp> createState() => _HandoffAppState();
}

class _HandoffAppState extends State<HandoffApp> {
  final _session = getIt<SessionCubit>();

  /// Tạo 1 lần: AppUiScope dựng lại khi đổi kích thước màn, không được tạo router mới (mất lịch sử điều hướng).
  late final GoRouter _router = buildRouter(_session);

  @override
  Widget build(BuildContext context) => BlocProvider.value(
        value: _session,
        // Giao diện chép từ app cũ: ScreenUtil + theme Roboto/xanh #3B82F6 (common/theme/).
        child: AppUiScope(
          builder: (context, theme) => MaterialApp.router(
            title: 'Handoff',
            locale: AppUiScope.locale,
            supportedLocales: AppUiScope.supportedLocales,
            localizationsDelegates: AppUiScope.localizationsDelegates,
            debugShowCheckedModeBanner: false,
            theme: theme,
            scaffoldMessengerKey: HandoffApp.messengerKey,
            routerConfig: _router,
            // Thanh tiến trình trên cùng + báo xong / lỗi cho mọi màn (common/widgets/app_shell.dart).
            builder: (context, child) => AppShell(
              tasks: getIt<BackgroundTasks>(),
              messengerKey: HandoffApp.messengerKey,
              child: ChatPaymentFeedback(messengerKey: HandoffApp.messengerKey, router: _router, child: child!),
            ),
          ),
        ),
      );
}
