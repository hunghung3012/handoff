import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/auth/firebase_auth_service.dart';
import '../../../core/di/injector.dart';
import '../../../core/session/session_cubit.dart';
import '../../../core/result/result.dart';
import '../../admin/admin_prices_screen.dart';
import '../../clients/presentation/clients_screen.dart';
import '../../invites/presentation/invites_screen.dart';
import '../../profile/profile_screen.dart';
import '../../projects/presentation/projects_screen.dart';

/// Màn chính theo vai: thợ (Dự án, Khách hàng), khách (Lời mời, Dự án).
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  /// J1: tài khoản quản trị (gateway quyết định) thấy nút nạp công bố giá.
  bool _admin = false;

  @override
  void initState() {
    super.initState();
    getIt<AdminRepository>().isAdmin().then((r) {
      if (mounted && r is Ok<bool> && r.value) setState(() => _admin = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<SessionCubit>().state.user!;
    final isContractor = user.role == UserRole.contractor;
    final tabs = isContractor
        ? const [
            (Icons.home_work_outlined, 'Dự án', ProjectsScreen(canCreate: true)),
            (Icons.people_outline, 'Khách hàng', ClientsScreen()),
            (Icons.badge_outlined, 'Hồ sơ', ProfileScreen()),
          ]
        : const [
            (Icons.mail_outline, 'Lời mời', InvitesScreen()),
            (Icons.home_work_outlined, 'Dự án', ProjectsScreen(canCreate: false)),
          ];
    return Scaffold(
      appBar: AppBar(
        title: Text('Handoff · ${isContractor ? 'Thợ' : 'Khách'} ${user.phone ?? user.email ?? user.uid}${user.dev ? ' (ảo)' : ''}'),
        actions: [
          if (_admin)
            IconButton(
              tooltip: 'Nạp công bố giá',
              icon: const Icon(Icons.admin_panel_settings_outlined),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AdminPricesScreen())),
            ),
          IconButton(
            tooltip: 'Đăng xuất',
            icon: const Icon(Icons.logout),
            onPressed: () async {
              if (!user.dev) await getIt<FirebaseAuthService>().signOut();
              if (context.mounted) await context.read<SessionCubit>().signOut();
            },
          ),
        ],
      ),
      body: IndexedStack(index: _tab, children: [for (final t in tabs) t.$3]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [for (final t in tabs) NavigationDestination(icon: Icon(t.$1), label: t.$2)],
      ),
    );
  }
}
