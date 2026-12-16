import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/i18n/labels.dart';
import '../../../core/maps/maps.dart';
import '../../../core/session/session_cubit.dart';
import '../../acceptance/acceptance_tab.dart';
import '../../change_orders/change_orders_tab.dart';
import '../../estimates/presentation/estimates_tab.dart';
import '../../payments/presentation/payments_tab.dart';
import '../../assistant/presentation/proposals_tab.dart';
import '../../profile/profile_screen.dart';
import '../../quotes/data/quotes_repository.dart';
import '../../quotes/presentation/quotes_tab.dart';
import '../../rooms/presentation/rooms_tab.dart';
import '../data/projects_repository.dart';

const projectStatusLabel = {
  'surveying': 'Khảo sát',
  'quoted': 'Đã báo giá',
  'contracted': 'Đã ký',
  'in_progress': 'Đang thi công',
  'acceptance': 'Nghiệm thu',
  'warranty': 'Bảo hành',
  'closed': 'Đóng',
  'cancelled': 'Huỷ',
};

/// Chi tiết dự án: mỗi bước nghiệp vụ 1 tab. Thợ sửa được, khách chỉ xem / duyệt.
class ProjectDetailScreen extends StatefulWidget {
  const ProjectDetailScreen({super.key, required this.projectId, required this.title});
  final String projectId;
  final String title;

  @override
  State<ProjectDetailScreen> createState() => _ProjectDetailScreenState();
}

class _ProjectDetailScreenState extends State<ProjectDetailScreen> {
  /// Dự án (trạng thái, hợp đồng, vị trí). Có cache: mở lại dự án hiện ngay rồi làm mới nền.
  late final _loader = AsyncLoader<Map<String, dynamic>>(
    () => getIt<ProjectsRepository>().get(widget.projectId),
    cacheKey: 'project:${widget.projectId}',
    cache: getIt<SwrCache>(),
    tasks: getIt<BackgroundTasks>(),
    label: 'Tải dự án',
  );
  Map<String, dynamic>? get _project => _loader.data;

  /// Đổi key → tab con dựng lại và tải lại dữ liệu (sau khi trạng thái dự án đổi).
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _loader.addListener(_rebuild);
    _loadProject();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _loader
      ..removeListener(_rebuild)
      ..dispose();
    super.dispose();
  }

  Future<void> _loadProject() => _loader.load();

  void _changed() {
    _loadProject();
    setState(() => _gen++);
  }

  @override
  Widget build(BuildContext context) {
    // Tab chỉ dựng khi đã có dự án: tránh dựng tab với trạng thái rỗng rồi dựng lại (tải 2 lần) khi dự án về.
    if (_project == null) {
      final err = _loader.value.error;
      return Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: err != null && !_loader.value.loading
            ? ErrorState(message: err.message, onRetry: _loadProject)
            : const SkeletonList.cards(lines: 2, thumbs: true),
      );
    }
    final isContractor = context.watch<SessionCubit>().state.user?.role == UserRole.contractor;
    final id = widget.projectId;
    final st = _project?['status'] as String?;
    // Chỉ hiện thao tác server cho phép ở trạng thái hiện tại (server vẫn chặn nếu gọi sai).
    final beforeContract = st == 'surveying' || st == 'quoted';
    final building = st == 'contracted' || st == 'in_progress';
    final tabs = <(String, Widget Function(BuildContext))>[
      (L.area, (_) => RoomsTab(key: ValueKey('rooms$_gen$st'), projectId: id, canEdit: isContractor && beforeContract)),
      if (isContractor)
        (
          'Dự toán',
          (ctx) => EstimatesTab(
            key: ValueKey('est$_gen$st'),
            canEdit: beforeContract,
            projectId: id,
            onCreateQuote: (e) async {
              final r = await getIt<QuotesRepository>().create(id, e['id'] as String);
              if (!ctx.mounted) return;
              r.when(
                ok: (_) {
                  _changed();
                  DefaultTabController.of(ctx).animateTo(2);
                },
                err: (err) => ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(err.message))),
              );
            },
          ),
        ),
      // C5: khách xem đề xuất vật liệu thợ đã chốt (thợ dùng chat AI trong tab Dự toán).
      if (!isContractor) ('Đề xuất', (_) => ProposalsTab(key: ValueKey('prop$_gen'), projectId: id)),
      (
        'Báo giá',
        (_) => QuotesTab(key: ValueKey('quotes$_gen'), projectId: id, isContractor: isContractor, onChanged: _changed),
      ),
      (
        'Tiến độ',
        (_) => ProgressTab(
          key: ValueKey('prog$_gen$st'),
          projectId: id,
          isContractor: isContractor && building,
          onChanged: _changed,
        ),
      ),
      (
        'Thanh toán',
        (_) => PaymentsTab(key: ValueKey('pay$_gen'), projectId: id, isContractor: isContractor, onChanged: _changed),
      ),
      (
        'Phát sinh',
        (_) => ChangeOrdersTab(
          key: ValueKey('co$_gen$st'),
          projectId: id,
          isContractor: isContractor,
          canCreate: isContractor && (building || st == 'acceptance'),
          onChanged: _changed,
        ),
      ),
      (
        'Nghiệm thu',
        (_) => AcceptanceTab(
          key: ValueKey('acc$_gen${_project?['status']}'),
          projectId: id,
          isContractor: isContractor,
          project: _project,
          onChanged: _changed,
        ),
      ),
    ];
    final p = _project;
    final contract = p?['contract'] as Map<String, dynamic>?;
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.title),
              if (p != null)
                Text(
                  '${projectStatusLabel[p['status']] ?? p['status']}'
                  '${contract != null ? ' · HĐ ${vnd((contract['totalVnd'] ?? contract['amountVnd']) as num)}' : ''}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
          actions: [
            if (!isContractor)
              IconButton(
                tooltip: 'Thợ phụ trách',
                icon: const Icon(Icons.engineering_outlined),
                onPressed: () => showContractorCard(context, id),
              ),
            if (contract != null)
              IconButton(
                tooltip: 'Hợp đồng PDF',
                icon: const Icon(Icons.description_outlined),
                onPressed: () => downloadPdf(context, '/v1/projects/$id/contract.pdf', 'hop-dong.pdf'),
              ),
            if (const ['acceptance', 'warranty', 'closed'].contains(p?['status']))
              IconButton(
                tooltip: 'Biên bản nghiệm thu PDF',
                icon: const Icon(Icons.fact_check_outlined),
                onPressed: () => downloadPdf(context, '/v1/projects/$id/acceptance.pdf', 'bien-ban-nghiem-thu.pdf'),
              ),
          ],
          bottom: TabBar(isScrollable: true, tabs: [for (final t in tabs) Tab(text: t.$1)]),
        ),
        body: Column(
          children: [
            // Vị trí công trình (module bản đồ dùng chung): bản đồ nhỏ chỉ xem + chỉ đường.
            if (Place.tryParse(p?['location']) case final loc?) PlacePreview(place: loc, height: 120),
            Expanded(
              child: Builder(builder: (ctx) => TabBarView(children: [for (final t in tabs) t.$2(ctx)])),
            ),
          ],
        ),
      ),
    );
  }
}
