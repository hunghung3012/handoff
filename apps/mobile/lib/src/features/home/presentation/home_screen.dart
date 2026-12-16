import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/session/session_cubit.dart';
import '../../clients/presentation/clients_screen.dart';
import '../../invites/presentation/invites_screen.dart';
import '../../projects/presentation/projects_screen.dart';

/// Màn chính (chép từ home_page của app cũ): IndexedStack + BottomNavigationBar cố định.
/// Thợ: Dự án · Khách hàng. Khách: Lời mời · Dự án. Hồ sơ / đăng xuất ở nút ⚙ trên header.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final user = context.watch<SessionCubit>().state.user!;
    final isContractor = user.role == UserRole.contractor;
    final tabs = isContractor
        ? const [(Icons.work, 'Dự án', ProjectsScreen(canCreate: true)), (Icons.people, 'Khách hàng', ClientsScreen())]
        : const [(Icons.mail, 'Lời mời', InvitesScreen()), (Icons.work, 'Dự án', ProjectsScreen(canCreate: false))];
    return Scaffold(
      body: IndexedStack(index: _tab, children: [for (final t in tabs) t.$3]),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _tab,
        onTap: (i) => setState(() => _tab = i),
        type: BottomNavigationBarType.fixed,
        items: [for (final t in tabs) BottomNavigationBarItem(icon: Icon(t.$1), label: t.$2)],
      ),
    );
  }
}
