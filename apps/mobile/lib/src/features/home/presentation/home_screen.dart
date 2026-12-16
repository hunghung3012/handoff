import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/session/session_cubit.dart';
import '../../clients/presentation/clients_screen.dart';
import '../../invites/presentation/invites_screen.dart';
import '../../projects/presentation/projects_screen.dart';
import '../../quotes/presentation/quotes_screen.dart';

/// Màn chính (chép từ home_page của app cũ): IndexedStack + BottomNavigationBar cố định.
/// Thợ: Dự án · Báo giá · Khách hàng (app cũ: Projects · Invoices · Proposals · Clients; Hoá đơn làm sau).
/// Khách: Lời mời · Dự án · Báo giá. Hồ sơ / đăng xuất ở nút ⚙ trên header.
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
        ? <(IconData, String, Widget)>[
            (Icons.work, 'Dự án', const ProjectsScreen(canCreate: true)),
            (Icons.description, 'Báo giá', QuotesScreen(isContractor: true, onNew: () => setState(() => _tab = 0))),
            (Icons.people, 'Khách hàng', const ClientsScreen()),
          ]
        : <(IconData, String, Widget)>[
            (Icons.mail, 'Lời mời', const InvitesScreen()),
            (Icons.work, 'Dự án', const ProjectsScreen(canCreate: false)),
            (Icons.description, 'Báo giá', const QuotesScreen(isContractor: false)),
          ];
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
