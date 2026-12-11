import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'core/di/injector.dart';
import 'core/router/app_router.dart';
import 'core/session/session_cubit.dart';

class HandoffApp extends StatelessWidget {
  const HandoffApp({super.key});

  @override
  Widget build(BuildContext context) {
    final session = getIt<SessionCubit>();
    return BlocProvider.value(
      value: session,
      child: MaterialApp.router(
        title: 'Handoff',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorSchemeSeed: const Color(0xFF2F6FDE), useMaterial3: true),
        routerConfig: buildRouter(session),
      ),
    );
  }
}
