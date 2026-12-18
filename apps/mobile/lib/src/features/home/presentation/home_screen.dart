import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/session/session_cubit.dart';
import '../../clients/presentation/clients_screen.dart';
import '../../invites/presentation/invites_screen.dart';
import '../../projects/presentation/projects_screen.dart';
import '../../quotes/presentation/quotes_screen.dart';
import '../../catalog/presentation/materials_tab.dart';

/// Màn chính (chép từ home_page của app cũ): IndexedStack + BottomNavigationBar cố định.
/// Thợ: Dự án · Báo giá · Khách hàng · Vật tư.
/// Khách: Lời mời · Dự án · Báo giá. Hồ sơ / đăng xuất ở nút ⚙ trên header.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.initialTab = 0});
  final int initialTab;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late int _tab = widget.initialTab;

  /// Tab đã mở ít nhất 1 lần (tab nặng chỉ dựng khi cần, rồi giữ trạng thái trong IndexedStack).
  late final _opened = <int>{0, widget.initialTab};

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      _tab = widget.initialTab;
      _opened.add(_tab);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<SessionCubit>().state.user!;
    final isContractor = user.role == UserRole.contractor;
    final tab = !isContractor && _tab == 3 ? 0 : _tab;
    final tabs = isContractor
        ? <(IconData, String, Widget)>[
            (Icons.work, 'Dự án', const ProjectsScreen(canCreate: true)),
            (Icons.description, 'Báo giá', QuotesScreen(isContractor: true, onNew: () => setState(() => _tab = 0))),
            (Icons.people, 'Khách hàng', const ClientsScreen()),
            // C6 [3]: chỉ dựng tab Vật tư khi mở lần đầu.
            (Icons.inventory_2_outlined, 'Vật tư', _opened.contains(3) ? const MaterialsTab() : const SizedBox.shrink()),
          ]
        : <(IconData, String, Widget)>[
            (Icons.mail, 'Lời mời', const InvitesScreen()),
            (Icons.work, 'Dự án', const ProjectsScreen(canCreate: false)),
            (Icons.description, 'Báo giá', const QuotesScreen(isContractor: false)),
          ];
    return Scaffold(
      body: IndexedStack(index: tab, children: [for (final t in tabs) t.$3]),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: tab,
        onTap: (i) => setState(() {
          _tab = i;
          _opened.add(i);
        }),
        type: BottomNavigationBarType.fixed,
        items: [for (final t in tabs) BottomNavigationBarItem(icon: Icon(t.$1), label: t.$2)],
      ),
    );
  }
}
