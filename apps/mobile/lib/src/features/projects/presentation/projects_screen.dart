import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:pull_down_button/pull_down_button.dart';
import 'package:shimmer/shimmer.dart' as sh;

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/maps/maps.dart';
import '../../clients/domain/client.dart';
import '../../clients/presentation/client_selection_sheet.dart';
import '../../home/presentation/settings_sheet.dart';
import '../data/projects_repository.dart';
import '../domain/project.dart';

part 'widgets/filter_chip.dart';
part 'widgets/project_card.dart';
part 'widgets/status_bottom_sheet.dart';
part 'widgets/new_project_sheet.dart';

/// Tab Dự án (chép từ project_tab của app cũ): header ⚙ 🔔 🔍 + Mới, chip lọc 8 trạng thái có số đếm, thẻ dự án.
/// Thợ tạo dự án (B1) và đổi trạng thái tay được ở bước cho phép (huỷ / đóng); khách chỉ xem.
class ProjectsScreen extends StatefulWidget {
  const ProjectsScreen({super.key, required this.canCreate, this.repo});
  final bool canCreate;
  final ProjectsRepository? repo;

  @override
  State<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState extends State<ProjectsScreen> {
  late final _repo = widget.repo ?? getIt<ProjectsRepository>();
  late final _loader = AsyncLoader<List<Project>>(
    _repo.list,
    cacheKey: 'projects',
    cache: getIt.isRegistered<SwrCache>() ? getIt<SwrCache>() : null,
    tasks: getIt.isRegistered<BackgroundTasks>() ? getIt<BackgroundTasks>() : null,
    label: 'Tải dự án',
  );

  /// Chip đang chọn. Chưa chọn thì lấy trạng thái đầu tiên có dự án (giống app cũ mở tab đầu).
  ProjectStatus? _selected;
  bool _searching = false;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    _loader.load();
  }

  @override
  void dispose() {
    _search.dispose();
    _loader.dispose();
    super.dispose();
  }

  Future<void> _reload() => _loader.load();

  Map<ProjectStatus, int> _counts(List<Project> items) {
    final m = {for (final s in ProjectStatus.values) s: 0};
    for (final p in items) {
      m[p.projectStatus] = m[p.projectStatus]! + 1;
    }
    return m;
  }

  ProjectStatus _current(List<Project> items) {
    if (_selected != null) return _selected!;
    final counts = _counts(items);
    return ProjectStatus.values.firstWhere((s) => counts[s]! > 0, orElse: () => ProjectStatus.surveying);
  }

  List<Project> _visible(List<Project> items) {
    final q = _search.text.trim().toLowerCase();
    // Đang tìm thì tìm trên mọi trạng thái.
    if (_searching && q.isNotEmpty) {
      return [
        for (final p in items)
          if ('${p.name} ${p.address} ${p.counterpartName ?? ''}'.toLowerCase().contains(q)) p,
      ];
    }
    final st = _current(items);
    return [
      for (final p in items)
        if (p.projectStatus == st) p,
    ];
  }

  void _open(Project p) =>
      context.push('/projects/${p.id}?name=${Uri.encodeQueryComponent(p.name)}').then((_) => _reload());

  Future<void> _create() async {
    final created = await NewProjectSheet.show(context, repo: _repo);
    if (created == null || !mounted) return;
    setState(() => _selected = created.projectStatus);
    await _reload();
    if (mounted) _open(created);
  }

  Future<void> _changeStatus(Project p) async {
    final to = await StatusBottomSheet.show(context, current: p.projectStatus, canChange: widget.canCreate);
    if (to == null || !mounted) return;
    final action = p.projectStatus.manualActionTo(to)!;
    var ok = false;
    // Hộp thoại tự đóng khi bấm nút (như app cũ); onSubmit chỉ ghi nhận đồng ý.
    await showDialog<void>(
      context: context,
      builder: (ctx) => AppCupertinoAlertDialog(
        title: action == 'cancel' ? 'Huỷ dự án?' : 'Đóng dự án?',
        content: action == 'cancel'
            ? 'Dự án "${p.name}" chuyển sang Huỷ, không làm tiếp được.'
            : 'Dự án "${p.name}" chuyển sang Đóng. Đợt giữ lại bảo hành sẽ đến hạn.',
        titleColor: action == 'cancel' ? Colors.red : null,
        submitButtonTitle: action == 'cancel' ? 'Huỷ dự án' : 'Đóng dự án',
        onSubmit: () => ok = true,
      ),
    );
    if (!ok || !mounted) return;
    final r = await _repo.act(p.id, action);
    if (!mounted) return;
    r.when(
      ok: (_) {
        setState(() => _selected = to);
        context.toast('Dự án đã chuyển sang ${to.label}');
        _reload();
      },
      err: (e) => context.toast(e.message),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    body: SafeArea(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: UIConst.horizontalPadding.w, vertical: UIConst.verticalPadding.h),
        child: ValueListenableBuilder<LoadState<List<Project>>>(
          valueListenable: _loader,
          builder: (context, s, _) {
            final items = s.data ?? const <Project>[];
            final counts = _counts(items);
            final current = _current(items);
            return Column(
              children: [
                _Header(
                  canCreate: widget.canCreate,
                  searching: _searching,
                  onSearch: () => setState(() {
                    _searching = !_searching;
                    if (!_searching) _search.clear();
                  }),
                  onNew: _create,
                  pending: [
                    for (final p in items)
                      if (p.awaitingClient && p.projectStatus != ProjectStatus.cancelled) p,
                  ],
                  onOpen: _open,
                ),
                if (_searching)
                  Padding(
                    padding: EdgeInsets.only(top: 12.h),
                    child: AppTextField(
                      key: const Key('project-search'),
                      controller: _search,
                      autofocus: true,
                      hintText: 'Tìm theo tên dự án, địa chỉ, khách',
                      borderRadius: BorderRadius.circular(12.r),
                      prefixIcon: Padding(
                        padding: const EdgeInsets.only(left: 16),
                        child: Icon(Icons.search, color: Colors.grey, size: 20.w),
                      ),
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.only(top: 12.h, bottom: 4.h),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _FilterChipRow(
                      counts: counts,
                      selected: _searching && _search.text.trim().isNotEmpty ? null : current,
                      onTap: (st) => setState(() {
                        _selected = st;
                        _searching = false;
                        _search.clear();
                      }),
                    ),
                  ),
                ),
                Expanded(
                  child: AsyncView<List<Project>>(
                    loader: _loader,
                    skeleton: ListView.builder(
                      padding: EdgeInsets.only(top: 12.h),
                      itemCount: 4,
                      itemBuilder: (_, _) => const ProjectShimmerLoadingCard(),
                    ),
                    builder: (context, items) {
                      final list = _visible(items);
                      if (list.isEmpty) {
                        return LayoutBuilder(
                          builder: (_, c) => SingleChildScrollView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(minHeight: c.maxHeight),
                              child: _EmptyState(
                                canCreate: widget.canCreate,
                                onCreate: _create,
                                hasAny: items.isNotEmpty,
                              ),
                            ),
                          ),
                        );
                      }
                      return ListView.builder(
                        padding: EdgeInsets.only(top: 12.h),
                        physics: const AlwaysScrollableScrollPhysics(),
                        itemCount: list.length,
                        itemBuilder: (context, i) => ProjectCard(
                          project: list[i],
                          isContractor: widget.canCreate,
                          onTap: () => _open(list[i]),
                          onTapProjectStatus: () => _changeStatus(list[i]),
                        ),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header({
    required this.canCreate,
    required this.searching,
    required this.onSearch,
    required this.onNew,
    required this.pending,
    required this.onOpen,
  });

  final bool canCreate;
  final bool searching;
  final VoidCallback onSearch;
  final VoidCallback onNew;
  final List<Project> pending;
  final ValueChanged<Project> onOpen;

  Widget _circle(IconData icon, VoidCallback onTap, {Key? key, Color? color}) => AppCircleButton(
    key: key,
    icon: Icon(icon, size: 18.sp, color: color ?? ColorName.gray55),
    onTap: onTap,
    margin: EdgeInsets.symmetric(horizontal: 3.w),
    padding: 9.w,
  );

  void _showPending(BuildContext context) => AppBottomSheet.show<void>(
    context,
    builder: (ctx) => AppBottomSheet(
      title: 'Chờ khách nhận lời mời',
      child: pending.isEmpty
          ? AppText('Khách đã nhận lời mời ở mọi dự án.', textColor: ColorName.gray77, padding: EdgeInsets.all(24.w))
          : ListView(
              shrinkWrap: true,
              children: [
                for (final p in pending)
                  ListTile(
                    leading: const Icon(Icons.mark_email_unread_outlined, color: ColorName.primary),
                    title: AppText(p.name, fontWeight: FontWeight.w600, textAlign: TextAlign.left),
                    subtitle: AppText(
                      p.counterpartName ?? p.address,
                      fontSize: 13,
                      textColor: ColorName.gray77,
                      textAlign: TextAlign.left,
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      onOpen(p);
                    },
                  ),
              ],
            ),
    ),
  );

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const Expanded(
        child: AppText(
          'Dự án',
          fontSize: 26,
          fontWeight: FontWeight.w700,
          textAlign: TextAlign.left,
          enableAutoResize: true,
        ),
      ),
      _circle(Icons.settings_outlined, () => SettingsSheet.show(context), key: const Key('open-settings')),
      if (canCreate)
        Stack(
          clipBehavior: Clip.none,
          children: [
            _circle(
              Icons.notifications_none_rounded,
              () => _showPending(context),
              key: const Key('open-pending-invites'),
            ),
            if (pending.isNotEmpty)
              Positioned(
                right: 4.w,
                top: 2.h,
                child: Container(
                  width: 8.w,
                  height: 8.w,
                  decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                ),
              ),
          ],
        ),
      _circle(searching ? Icons.close_rounded : Icons.search_rounded, onSearch, key: const Key('toggle-search')),
      if (canCreate) ...[
        SizedBox(width: 6.w),
        AppButton(
          key: const Key('new-project'),
          title: '+ Mới',
          height: 36,
          width: 80,
          style: const AppButtonStyle(backgroundColor: ColorName.primary, textColor: Colors.white),
          onPressed: onNew,
        ),
      ],
    ],
  );
}

class _FilterChipRow extends StatelessWidget {
  const _FilterChipRow({required this.counts, required this.selected, required this.onTap});

  final Map<ProjectStatus, int> counts;
  final ProjectStatus? selected;
  final ValueChanged<ProjectStatus> onTap;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final (i, st) in ProjectStatus.values.indexed)
          Padding(
            padding: EdgeInsets.only(right: i == ProjectStatus.values.length - 1 ? 0 : 8.w),
            child: _FilterChip(
              key: Key('chip-${st.code}'),
              label: st.label,
              count: counts[st] ?? 0,
              isSelected: selected == st,
              onTap: () => onTap(st),
            ),
          ),
      ],
    ),
  );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.canCreate, required this.onCreate, required this.hasAny});
  final bool canCreate;
  final VoidCallback onCreate;
  final bool hasAny;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: 32.w),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(color: ColorName.whiteEE, shape: BoxShape.circle),
            child: Assets.icons.icWorkOutline.svg(width: 34.w, color: ColorName.gray99),
          ),
          AppText(
            hasAny ? 'Không có dự án ở mục này' : 'Quản lý dự án thật dễ dàng',
            fontSize: 17,
            fontWeight: FontWeight.w700,
            maxLines: 2,
            padding: EdgeInsets.only(top: 20.h, bottom: 4.h),
          ),
          AppText(
            canCreate
                ? 'Tạo dự án, đo khu vực, lập dự toán với AI, gửi báo giá và theo dõi giá trị dự án ở một nơi.'
                : 'Chấp nhận lời mời của thợ để xem dự án.',
            textColor: ColorName.gray77,
            maxLines: 3,
            padding: EdgeInsets.only(top: 4.h, bottom: 24.h),
          ),
          if (canCreate) AppButton(title: 'Tạo dự án', buttonType: ButtonType.outline, onPressed: onCreate),
        ],
      ),
    ),
  );
}
