import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'common/common.dart';
import 'core/di/injector.dart';
import 'core/router/app_router.dart';
import 'core/session/session_cubit.dart';

class HandoffApp extends StatelessWidget {
  const HandoffApp({super.key});

  /// SnackBar báo kết quả tác vụ nền hiện được ở bất kỳ màn nào.
  static final messengerKey = GlobalKey<ScaffoldMessengerState>();

  @override
  Widget build(BuildContext context) {
    final session = getIt<SessionCubit>();
    return BlocProvider.value(
      value: session,
      // Giao diện chép từ app cũ: ScreenUtil + theme Roboto/xanh #3B82F6 (common/theme/).
      child: AppUiScope(
        builder: (context, theme) => MaterialApp.router(
          title: 'Handoff',
          debugShowCheckedModeBanner: false,
          theme: theme,
          scaffoldMessengerKey: messengerKey,
          routerConfig: buildRouter(session),
          // Thanh tiến trình trên cùng + báo xong / lỗi cho mọi màn (common/widgets/app_shell.dart).
          builder: (context, child) =>
              AppShell(tasks: getIt<BackgroundTasks>(), messengerKey: messengerKey, child: child!),
        ),
      ),
    );
  }
}
