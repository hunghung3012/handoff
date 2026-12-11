import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/session/session_cubit.dart';
import '../../estimates/presentation/estimates_tab.dart';
import '../../rooms/presentation/rooms_tab.dart';

/// Chi tiết dự án: mỗi bước nghiệp vụ 1 tab. Thợ sửa được, khách chỉ xem / duyệt.
class ProjectDetailScreen extends StatelessWidget {
  const ProjectDetailScreen({super.key, required this.projectId, required this.title});
  final String projectId;
  final String title;

  @override
  Widget build(BuildContext context) {
    final isContractor = context.watch<SessionCubit>().state.user?.role == UserRole.contractor;
    final tabs = <(String, Widget)>[
      ('Phòng', RoomsTab(projectId: projectId, canEdit: isContractor)),
      if (isContractor) ('Dự toán', EstimatesTab(projectId: projectId)),
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Text(title),
          bottom: TabBar(isScrollable: true, tabs: [for (final t in tabs) Tab(text: t.$1)]),
        ),
        body: TabBarView(children: [for (final t in tabs) t.$2]),
      ),
    );
  }
}
