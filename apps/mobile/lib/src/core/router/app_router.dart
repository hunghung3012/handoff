import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/login_screen.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/projects/presentation/project_detail_screen.dart';
import '../session/session_cubit.dart';

GoRouter buildRouter(SessionCubit session) => GoRouter(
      initialLocation: '/',
      refreshListenable: _StreamListenable(session.stream),
      redirect: (_, state) {
        final loggedIn = session.state.user != null;
        if (!loggedIn && state.matchedLocation != '/login') return '/login';
        if (loggedIn && state.matchedLocation == '/login') return '/';
        return null;
      },
      routes: [
        GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
        GoRoute(path: '/', builder: (_, s) => HomeScreen(initialTab: s.uri.queryParameters['tab'] == 'materials' ? 3 : 0)),
        // C6 [6]: chuyển lối vào cũ sang tab Vật tư.
        GoRoute(
          path: '/dev/materials',
          redirect: (_, _) => '/?tab=materials',
        ),
        GoRoute(
          path: '/projects/:id',
          builder: (_, s) => ProjectDetailScreen(
            projectId: s.pathParameters['id']!,
            title: s.uri.queryParameters['name'] ?? 'Dự án',
            initialTab: s.uri.queryParameters['tab'],
          ),
        ),
      ],
    );

class _StreamListenable extends ChangeNotifier {
  _StreamListenable(Stream<dynamic> s) {
    _sub = s.listen((_) => notifyListeners());
  }
  late final StreamSubscription<dynamic> _sub;
  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
