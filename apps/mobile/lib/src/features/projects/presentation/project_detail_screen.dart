import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:pull_down_button/pull_down_button.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/i18n/labels.dart';
import '../../../core/session/session_cubit.dart';
import '../../acceptance/acceptance_tab.dart';
import '../../assistant/presentation/proposals_tab.dart';
import '../../change_orders/change_orders_tab.dart';
import '../../estimates/data/estimates_repository.dart';
import '../../estimates/presentation/estimates_tab.dart';
import '../../payments/presentation/payments_tab.dart';
import '../../schedule/presentation/progress_tab.dart';
import '../../profile/profile_screen.dart';
import '../../quotes/data/quotes_repository.dart';
import '../../quotes/presentation/quotes_tab.dart';
import '../../rooms/presentation/rooms_tab.dart';
import '../data/projects_repository.dart';
import '../domain/project.dart';
import 'overview_tab.dart';
import 'projects_screen.dart' show StatusBottomSheet;

/// Chi tiết dự án (chép bố cục project_detail_page của app cũ): nút ‹ ⋮ + tròn, tên to, nhãn trạng thái + vị trí,
/// TabBar gạch chân, nội dung mỗi tab là thẻ trắng. Tab theo nghiệp vụ Handoff; thợ sửa được, khách chỉ xem / duyệt.
class ProjectDetailScreen extends StatefulWidget {
  const ProjectDetailScreen({super.key, required this.projectId, required this.title, this.initialTab});
  final String projectId;
  final String title;

  /// Tab mở sẵn (tên trong [_Tab], vd. 'changeOrders' khi bấm "Tạo phát sinh" ở tab Báo giá toàn cục).
  final String? initialTab;

  @override
  State<ProjectDetailScreen> createState() => _ProjectDetailScreenState();
}

/// Mã tab (để menu + chuyển tới đúng tab).
enum _Tab { overview, rooms, estimates, proposals, quotes, changeOrders, progress, payments, acceptance }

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

  void _goTo(BuildContext ctx, List<_Tab> tabs, _Tab t) {
    final i = tabs.indexOf(t);
    if (i >= 0) DefaultTabController.of(ctx).animateTo(i);
  }

  final _estimatesKey = GlobalKey<EstimatesTabState>();

  /// Menu + → Dự toán mới (app cũ: New estimate mở chat AI): sang tab Dự toán và mở chat AI.
  Future<void> _newEstimate(BuildContext ctx, List<_Tab> tabs) async {
    _goTo(ctx, tabs, _Tab.estimates);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    await _estimatesKey.currentState?.openBuilder(fromChat: true);
  }

  final _changeOrdersKey = GlobalKey<ChangeOrdersTabState>();

  /// Menu + → Phát sinh mới / "Tạo phát sinh" trên báo giá đã duyệt: sang tab Phát sinh và mở trang lập.
  Future<void> _newChangeOrder(BuildContext ctx, List<_Tab> tabs) async {
    _goTo(ctx, tabs, _Tab.changeOrders);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    await _changeOrdersKey.currentState?.openCreate();
  }

  /// Menu + → Báo giá mới: lập báo giá nháp từ dự toán mới nhất (E1), rồi mở tab Báo giá.
  Future<void> _newQuote(BuildContext ctx, List<_Tab> tabs) async {
    final ests = await getIt<EstimatesRepository>().list(widget.projectId);
    if (!ctx.mounted) return;
    final list = ests.when(ok: (v) => v, err: (_) => const <Map<String, dynamic>>[]);
    if (list.isEmpty) {
      ctx.toast('Chưa có dự toán. Lập dự toán ở tab Dự toán trước.');
      return _goTo(ctx, tabs, _Tab.estimates);
    }
    final newest = list.reduce((a, b) => '${b['createdAt']}'.compareTo('${a['createdAt']}') > 0 ? b : a);
    await _createQuote(ctx, tabs, newest);
  }

  /// "Chuyển thành báo giá" (app cũ: Convert to proposal): báo giá nháp từ dự toán ở mức giá chọn (E1).
  Future<void> _createQuote(
    BuildContext ctx,
    List<_Tab> tabs,
    Map<String, dynamic> estimate, [
    String tier = 'median',
  ]) async {
    final r = await getIt<QuotesRepository>().create(widget.projectId, estimate['id'] as String, priceTier: tier);
    if (!ctx.mounted) return;
    r.when(
      ok: (_) {
        ctx.toast('Đã lập báo giá nháp từ dự toán');
        _changed();
        _goTo(ctx, tabs, _Tab.quotes);
      },
      err: (e) => ctx.toast(e.message),
    );
  }

  Future<void> _status(BuildContext ctx, ProjectStatus st, bool isContractor) async {
    final to = await StatusBottomSheet.show(ctx, current: st, canChange: isContractor);
    if (to == null || !ctx.mounted) return;
    final action = st.manualActionTo(to)!;
    var ok = false;
    await showDialog<void>(
      context: ctx,
      builder: (_) => AppCupertinoAlertDialog(
        title: action == 'cancel' ? 'Huỷ dự án?' : 'Đóng dự án?',
        content: action == 'cancel'
            ? 'Dự án chuyển sang Huỷ, không làm tiếp được.'
            : 'Đợt giữ lại bảo hành sẽ đến hạn.',
        titleColor: action == 'cancel' ? Colors.red : null,
        submitButtonTitle: action == 'cancel' ? 'Huỷ dự án' : 'Đóng dự án',
        onSubmit: () => ok = true,
      ),
    );
    if (!ok) return;
    final r = await getIt<ProjectsRepository>().act(widget.projectId, action);
    if (!ctx.mounted) return;
    r.when(ok: (_) => _changed(), err: (e) => ctx.toast(e.message));
  }

  @override
  Widget build(BuildContext context) {
    // Tab chỉ dựng khi đã có dự án: tránh dựng tab với trạng thái rỗng rồi dựng lại (tải 2 lần) khi dự án về.
    if (_project == null) {
      final err = _loader.value.error;
      return Scaffold(
        backgroundColor: const Color(0xFFF8F8F8),
        appBar: AppPageHeader(title: widget.title),
        body: err != null && !_loader.value.loading
            ? ErrorState(message: err.message, onRetry: _loadProject)
            : const SkeletonList.cards(lines: 2, thumbs: true),
      );
    }
    final isContractor = context.watch<SessionCubit>().state.user?.role == UserRole.contractor;
    final p = _project!;
    final id = widget.projectId;
    final stCode = p['status'] as String;
    final st = ProjectStatus.fromCode(stCode);
    // Chỉ hiện thao tác server cho phép ở trạng thái hiện tại (server vẫn chặn nếu gọi sai).
    final beforeContract = st == ProjectStatus.surveying || st == ProjectStatus.quoted;
    final building = st == ProjectStatus.contracted || st == ProjectStatus.inProgress;
    final tabs = <_Tab>[
      _Tab.overview,
      _Tab.rooms,
      if (isContractor) _Tab.estimates,
      // C5: khách xem đề xuất vật liệu thợ đã chốt (thợ dùng chat AI ở Dự toán).
      if (!isContractor) _Tab.proposals,
      _Tab.quotes,
      _Tab.changeOrders,
      _Tab.progress,
      _Tab.payments,
      _Tab.acceptance,
    ];
    String title(_Tab t) => switch (t) {
      _Tab.overview => 'Tổng quan',
      _Tab.rooms => L.area,
      _Tab.estimates => 'Dự toán',
      _Tab.proposals => 'Đề xuất',
      _Tab.quotes => 'Báo giá',
      _Tab.changeOrders => 'Phát sinh',
      _Tab.progress => 'Tiến độ',
      _Tab.payments => 'Thanh toán',
      _Tab.acceptance => 'Nghiệm thu',
    };
    Widget body(BuildContext ctx, _Tab t) => switch (t) {
      _Tab.overview => OverviewTab(key: ValueKey('ov$_gen$stCode'), project: p, isContractor: isContractor, onChanged: _changed),
      _Tab.rooms => RoomsTab(
        key: ValueKey('rooms$_gen$stCode'),
        projectId: id,
        canEdit: isContractor && beforeContract,
      ),
      _Tab.estimates => EstimatesTab(
        key: _estimatesKey,
        canEdit: beforeContract,
        projectId: id,
        location: p['address'] as String?,
        onCreateQuote: (e, tier) => _createQuote(ctx, tabs, e, tier),
        /// B6 [3.3]: bấm Chi tiết ở thẻ tóm tắt tình trạng → sang tab Khu vực.
        onOpenRooms: () => _goTo(ctx, tabs, _Tab.rooms),
      ),
      _Tab.proposals => ProposalsTab(key: ValueKey('prop$_gen'), projectId: id),
      _Tab.quotes => QuotesTab(
        key: ValueKey('quotes$_gen'),
        projectId: id,
        isContractor: isContractor,
        onCreateChangeOrder: isContractor && (building || st == ProjectStatus.acceptance) ? () => _newChangeOrder(ctx, tabs) : null,
        onChanged: _changed,
      ),
      _Tab.changeOrders => ChangeOrdersTab(
        key: _changeOrdersKey,
        projectId: id,
        signedQuoteId: (p['contract'] as Map<String, dynamic>?)?['quoteId'] as String?,
        isContractor: isContractor,
        canCreate: isContractor && (building || st == ProjectStatus.acceptance),
        onChanged: _changed,
      ),
      _Tab.progress => ProgressTab(
        key: ValueKey('prog$_gen$stCode'),
        projectId: id,
        isContractor: isContractor,
        canEdit: building || st == ProjectStatus.acceptance,
        canChangePercent: building,
        onChanged: _changed,
      ),
      _Tab.payments => PaymentsTab(
        key: ValueKey('pay$_gen'),
        projectId: id,
        isContractor: isContractor,
        onChanged: _changed,
      ),
      _Tab.acceptance => AcceptanceTab(
        key: ValueKey('acc$_gen$stCode'),
        projectId: id,
        isContractor: isContractor,
        project: p,
        onChanged: _changed,
      ),
    };
    final createdAt = DateTime.tryParse('${p['createdAt']}');
    final start = tabs.indexWhere((t) => t.name == widget.initialTab);
    return DefaultTabController(
      length: tabs.length,
      initialIndex: start < 0 ? 0 : start,
      child: Builder(
        builder: (ctx) => Scaffold(
          backgroundColor: const Color(0xFFF8F8F8),
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(UIConst.horizontalPadding.w, 8.h, UIConst.horizontalPadding.w, 0),
                  child: Row(
                    children: [
                      AppCircleButton(
                        key: const Key('detail-back'),
                        icon: const Icon(Icons.arrow_back_rounded),
                        onTap: () => Navigator.of(context).maybePop(),
                        padding: 12,
                        backgroundColor: ColorName.whiteEE,
                        borderColor: Colors.transparent,
                      ),
                      const Spacer(),
                      PullDownButton(
                        itemBuilder: (_) => [
                          PullDownMenuItem(
                            onTap: () => _status(ctx, st, isContractor),
                            title: 'Trạng thái dự án',
                            icon: CupertinoIcons.circle,
                          ),
                          if (!isContractor)
                            PullDownMenuItem(
                              onTap: () => showContractorCard(ctx, id),
                              title: 'Thẻ thợ phụ trách',
                              icon: CupertinoIcons.person,
                            ),
                        ],
                        buttonBuilder: (_, show) => AppCircleButton(
                          key: const Key('detail-more'),
                          icon: const Icon(Icons.more_vert_rounded),
                          onTap: show,
                          padding: 12,
                          backgroundColor: ColorName.whiteEE,
                          borderColor: Colors.transparent,
                        ),
                      ),
                      if (isContractor) ...[
                        SizedBox(width: 8.w),
                        PullDownButton(
                          itemBuilder: (_) => [
                            PullDownMenuItem(
                              enabled: beforeContract,
                              onTap: () => _newEstimate(ctx, tabs),
                              title: 'Dự toán mới',
                              iconWidget: Assets.icons.icEstimate.svg(color: ColorName.primary, width: 20.w),
                            ),
                            PullDownMenuItem(
                              enabled: beforeContract,
                              onTap: () => _newQuote(ctx, tabs),
                              title: 'Báo giá mới',
                              iconWidget: Assets.icons.icProposal.svg(color: ColorName.primary, width: 20.w),
                            ),
                            PullDownMenuItem(
                              enabled: building || st == ProjectStatus.acceptance,
                              onTap: () => _newChangeOrder(ctx, tabs),
                              title: 'Phát sinh mới',
                              iconWidget: Assets.icons.icChangeOrder.svg(color: ColorName.primary, width: 20.w),
                            ),
                          ],
                          buttonBuilder: (_, show) => AppCircleButton(
                            key: const Key('detail-add'),
                            icon: const Icon(Icons.add_rounded, color: Colors.white),
                            onTap: show,
                            padding: 12,
                            backgroundColor: ColorName.primary,
                            borderColor: Colors.transparent,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                SizedBox(height: 18.h),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: UIConst.horizontalPadding.w),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (createdAt != null)
                        AppText(
                          'Tạo ngày ${createdAt.localized}',
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          textColor: ColorName.gray77,
                          textAlign: TextAlign.left,
                        ),
                      SizedBox(height: 4.h),
                      AppText(
                        (p['name'] as String?) ?? widget.title,
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        textColor: ColorName.black07,
                        textAlign: TextAlign.left,
                        maxLines: 2,
                        enableAutoResize: true,
                      ),
                      SizedBox(height: 14.h),
                      Wrap(
                        spacing: 10.w,
                        runSpacing: 10.h,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          InfoChip(
                            key: const Key('detail-status'),
                            icon: Icons.radio_button_unchecked_rounded,
                            label: st.label,
                            iconColor: st.color,
                            onTap: () => _status(ctx, st, isContractor),
                          ),
                          InfoChip(icon: Icons.location_on_outlined, label: (p['address'] as String?) ?? 'Vị trí'),
                        ],
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 18.h),
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border(bottom: BorderSide(color: ColorName.grayE8.withValues(alpha: 0.8))),
                  ),
                  /// UI [1]: căn chữ và gạch chân giữa vùng bấm của tab.
                  child: TabBar(
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    padding: EdgeInsets.symmetric(horizontal: (UIConst.horizontalPadding - 14).w),
                    labelPadding: EdgeInsets.symmetric(horizontal: 14.w),
                    indicatorSize: TabBarIndicatorSize.label,
                    splashBorderRadius: BorderRadius.circular(8.r),
                    overlayColor: WidgetStatePropertyAll(ColorName.primary.withValues(alpha: 0.06)),
                    indicatorColor: ColorName.primary,
                    indicatorWeight: 3,
                    dividerColor: Colors.transparent,
                    labelColor: ColorName.primary,
                    unselectedLabelColor: ColorName.gray77,
                    labelStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      fontFamily: FontFamily.roboto,
                    ),
                    unselectedLabelStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      fontFamily: FontFamily.roboto,
                    ),
                    tabs: [for (final t in tabs) Tab(text: title(t))],
                  ),
                ),
                SizedBox(height: 12.h),
                Expanded(child: TabBarView(children: [for (final t in tabs) body(ctx, t)])),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
