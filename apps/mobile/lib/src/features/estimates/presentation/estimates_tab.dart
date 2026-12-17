import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:pull_down_button/pull_down_button.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/photos/project_photos_repository.dart';
import '../../../core/result/result.dart';
import '../../assistant/presentation/assistant_chat_screen.dart' show openAssistantChat;
import '../../room_conditions/data/room_conditions_repository.dart';
import '../../room_conditions/presentation/room_conditions_section.dart';
import '../../rooms/data/rooms_repository.dart';
import '../data/estimates_repository.dart';
import 'compare_screen.dart';
import 'estimate_builder_screen.dart';
import 'estimate_detail_screen.dart';

const surfaceLabel = {'floor': 'Sàn', 'wall': 'Tường', 'ceiling': 'Trần'};

/// Tab Dự toán (thợ), giao diện app cũ: thẻ từng dự toán đã lưu (phương án) + nút "Chuyển thành báo giá";
/// chạm thẻ → màn hạng mục. Lập dự toán mới (chọn công việc theo bề mặt, logic Handoff) hoặc bắt đầu từ chat AI.
class EstimatesTab extends StatefulWidget {
  const EstimatesTab({
    super.key,
    required this.projectId,
    this.canEdit = true,
    this.onCreateQuote,
    this.location,
    this.repo,
    this.conditions,
  });
  final String projectId;

  /// Chỉ lập dự toán mới / chuyển thành báo giá trước khi ký.
  final bool canEdit;

  /// Chuyển thành báo giá nháp từ dự toán (E1), ở mức giá chọn.
  final Future<void> Function(Json estimate, String tier)? onCreateQuote;

  /// Địa chỉ công trình (hiện ở thẻ + màn hạng mục như app cũ).
  final String? location;
  final EstimatesRepository? repo;

  /// B6: mục Tình trạng phòng. null → dựng từ getIt nếu đã đăng ký (test không đăng ký thì ẩn).
  final RoomConditionsSection Function(BuildContext context)? conditions;

  @override
  State<EstimatesTab> createState() => EstimatesTabState();
}

class EstimatesTabState extends State<EstimatesTab> {
  late final _repo = widget.repo ?? getIt<EstimatesRepository>();
  late final _loader = AsyncLoader<List<Json>>(
    () => _repo.list(widget.projectId),
    cacheKey: 'estimates:${widget.projectId}',
    cache: getIt.isRegistered<SwrCache>() ? getIt<SwrCache>() : null,
    tasks: getIt.isRegistered<BackgroundTasks>() ? getIt<BackgroundTasks>() : null,
    label: 'Tải dự toán',
  );

  /// C4: chế độ chọn phương án để so sánh.
  bool _comparing = false;
  final Set<String> _cmp = {};

  @override
  void initState() {
    super.initState();
    _loader.load();
  }

  @override
  void dispose() {
    _loader.dispose();
    super.dispose();
  }

  /// Dự toán mới: màn chọn công việc (có thể mở sẵn vật liệu từ chat AI). Lưu xong mở luôn màn hạng mục.
  Future<void> openBuilder({bool fromChat = false}) async {
    final nav = Navigator.of(context);
    final lines = fromChat ? await openAssistantChat(context, widget.projectId, location: widget.location) : null;
    if (fromChat && lines == null) return;
    final saved = await nav.push<Json>(
      MaterialPageRoute(
        builder: (_) => EstimateBuilderScreen(projectId: widget.projectId, assistantLines: lines),
      ),
    );
    await _loader.load();
    if (saved != null && mounted) _open(saved);
  }

  void _open(Json e) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => EstimateDetailScreen(
        estimate: e,
        location: widget.location,
        onConvertToQuote: widget.canEdit && widget.onCreateQuote != null
            ? (e, tier) async {
                Navigator.of(context).pop();
                await widget.onCreateQuote!(e, tier);
              }
            : null,
      ),
    ),
  );

  Future<void> _rename(Json e) async {
    final c = TextEditingController(text: e['name'] as String? ?? '');
    String? v;
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const AppText('Tên phương án', fontWeight: FontWeight.w700, fontSize: 18),
        content: Padding(
          padding: EdgeInsets.only(top: 12.h),
          child: CupertinoTextField(
            controller: c,
            placeholder: 'vd. Cơ bản, Khá, Cao cấp',
            autofocus: true,
            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
            decoration: BoxDecoration(color: ColorName.whiteEE, borderRadius: BorderRadius.circular(8.r)),
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx),
            child: const AppText('Huỷ', textColor: ColorName.gray77),
          ),
          CupertinoDialogAction(
            onPressed: () {
              v = c.text.trim();
              Navigator.pop(ctx);
            },
            child: const AppText('Lưu', textColor: ColorName.primary, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
    c.dispose();
    if (v == null || v!.isEmpty || !mounted) return;
    final r = await _repo.rename(e['id'] as String, v!);
    if (!mounted) return;
    r.when(ok: (_) => _loader.load(), err: (err) => context.toast(err.message));
  }

  void _compare(List<Json> all) {
    final ids = [
      for (final e in all)
        if (_cmp.contains(e['id'])) e['id'] as String,
    ];
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CompareScreen(projectId: widget.projectId, estimateIds: ids),
      ),
    );
  }

  Widget? _conditions(BuildContext context) {
    if (widget.conditions != null) return widget.conditions!(context);
    if (!getIt.isRegistered<RoomConditionsRepository>()) return null;
    final rooms = getIt<RoomsRepository>(), photos = getIt<ProjectPhotosRepository>();
    return RoomConditionsSection(
      projectId: widget.projectId,
      canEdit: widget.canEdit,
      repo: getIt<RoomConditionsRepository>(),
      loadRooms: () async => switch (await rooms.list(widget.projectId)) {
        Ok(:final value) => Ok([for (final r in value) (r.id, r.name)]),
        Err(:final error) => Err(error),
      },
      uploadPhoto: (roomId, bytes, filename) async => switch (await photos.upload(
        widget.projectId,
        kind: 'survey',
        bytes: bytes,
        filename: filename,
        roomId: roomId,
      )) {
        Ok(:final value) => Ok(value.id),
        Err(:final error) => Err(error),
      },
    );
  }

  @override
  Widget build(BuildContext context) => AsyncView<List<Json>>(
    loader: _loader,
    skeleton: const SkeletonList.cards(count: 2, lines: 3),
    builder: (_, items) => ListView(
      padding: tabListPadding(),
      children: [
        ?_conditions(context),
        if (widget.canEdit)
          Padding(
            padding: EdgeInsets.only(bottom: 12.h),
            child: Row(
              children: [
                Expanded(
                  child: AppButton(
                    key: const Key('new-estimate'),
                    height: 35,
                    spacing: 8,
                    buttonType: ButtonType.outline,
                    prefixIcon: Icon(Icons.add, size: 22.sp, color: ColorName.primary),
                    title: 'Dự toán mới',
                    onPressed: openBuilder,
                  ),
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: AppButton(
                    key: const Key('open-assistant'),
                    height: 35,
                    spacing: 8,
                    prefixIcon: Icon(Icons.auto_awesome, size: 18.sp, color: Colors.white),
                    title: 'Chat AI',
                    onPressed: () => openBuilder(fromChat: true),
                  ),
                ),
              ],
            ),
          ),
        if (items.length >= 2)
          Padding(
            padding: EdgeInsets.only(bottom: 12.h),
            // Wrap: chữ dài (máy chữ to) thì nút xuống dòng, không tràn.
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                AppText(
                  _comparing ? 'Chọn 2–4 phương án để so sánh' : '${items.length} phương án',
                  fontSize: 13,
                  textColor: ColorName.gray77,
                  textAlign: TextAlign.left,
                ),
                Wrap(
                  children: [
                    if (_comparing)
                      GestureDetector(
                        behavior: HitTestBehavior.opaque, // AppText bỏ qua chạm (IgnorePointer)
                        key: const Key('compare-open'),
                        onTap: _cmp.length < 2 ? null : () => _compare(items),
                        child: AppText(
                          'So sánh (${_cmp.length})',
                          textColor: _cmp.length < 2 ? ColorName.grayAA : ColorName.primary,
                          fontWeight: FontWeight.w600,
                          padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 6.h),
                        ),
                      ),
                    GestureDetector(
                      key: const Key('compare-toggle'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() {
                        _comparing = !_comparing;
                        _cmp.clear();
                      }),
                      child: AppText(
                        _comparing ? 'Xong' : 'So sánh',
                        textColor: ColorName.primary,
                        fontWeight: FontWeight.w600,
                        padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 6.h),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        if (items.isEmpty)
          TabPlaceholder(
            title: 'Chưa có dự toán',
            icon: Icons.calculate_outlined,
            message: widget.canEdit
                ? 'Đo khu vực ở tab Khu vực, rồi lập dự toán hoặc nhờ chat AI gợi ý vật liệu.'
                : 'Dự án đã ký hợp đồng, không lập dự toán mới.',
          ),
        for (final e in items) ...[
          _EstimateCard(
            estimate: e,
            location: widget.location,
            selecting: _comparing,
            selected: _cmp.contains(e['id']),
            onSelect: (on) => setState(() {
              if (on && _cmp.length < 4) {
                _cmp.add(e['id'] as String);
              } else {
                _cmp.remove(e['id']);
              }
            }),
            onTap: () => _open(e),
            onRename: () => _rename(e),
            onConvert: widget.canEdit && widget.onCreateQuote != null ? () => widget.onCreateQuote!(e, 'median') : null,
          ),
          SizedBox(height: 12.h),
        ],
      ],
    ),
  );
}

/// Thẻ 1 dự toán (app cũ: _EstimateCard trong tab Estimates).
class _EstimateCard extends StatefulWidget {
  const _EstimateCard({
    required this.estimate,
    required this.onTap,
    required this.onRename,
    required this.selecting,
    required this.selected,
    required this.onSelect,
    this.location,
    this.onConvert,
  });

  final Json estimate;
  final String? location;
  final VoidCallback onTap;
  final VoidCallback onRename;
  final bool selecting;
  final bool selected;
  final ValueChanged<bool> onSelect;
  final Future<void> Function()? onConvert;

  @override
  State<_EstimateCard> createState() => _EstimateCardState();
}

class _EstimateCardState extends State<_EstimateCard> {
  bool _converting = false;

  Future<void> _convert() async {
    if (_converting) return;
    setState(() => _converting = true);
    await widget.onConvert!();
    if (mounted) setState(() => _converting = false);
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.estimate;
    final created = DateTime.tryParse('${e['createdAt']}');
    final total = ((e['result'] as Json?)?['totals'] as Json?)?['total'] as Json?;
    final items = (e['items'] as List?) ?? const [];
    final rooms = {for (final i in items) (i as Json)['roomName']}.whereType<String>().toList();
    return SectionCard(
      key: Key('estimate-${e['id']}'),
      onTap: widget.selecting ? () => widget.onSelect(!widget.selected) : widget.onTap,
      title: (e['name'] as String?) ?? 'Dự toán ${created.localized}',
      trailing: widget.selecting
          ? Checkbox(key: Key('cmp-${e['id']}'), value: widget.selected, onChanged: (v) => widget.onSelect(v ?? false))
          : PullDownButton(
              itemBuilder: (_) => [
                PullDownMenuItem(onTap: widget.onTap, title: 'Xem hạng mục', icon: CupertinoIcons.list_bullet),
                PullDownMenuItem(onTap: widget.onRename, title: 'Đặt tên phương án', icon: CupertinoIcons.pencil),
                if (widget.onConvert != null)
                  PullDownMenuItem(
                    onTap: _convert,
                    title: 'Chuyển thành báo giá',
                    icon: CupertinoIcons.arrow_right_arrow_left,
                  ),
              ],
              buttonBuilder: (_, showMenu) => GestureDetector(
                onTap: showMenu,
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 4.h),
                  child: Icon(Icons.more_vert_rounded, size: 22.sp, color: ColorName.gray77),
                ),
              ),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DetailRow(icon: Icons.location_on_outlined, label: widget.location ?? 'Vị trí'),
          SizedBox(height: 12.h),
          DetailRow(
            icon: Icons.attach_money_rounded,
            label: 'VND ${((total?['median'] as num?) ?? 0).toDouble().formattedPrice}',
          ),
          SizedBox(height: 12.h),
          DetailRow(
            icon: Icons.layers_outlined,
            label: '${items.length} hạng mục${rooms.isEmpty ? '' : ' · ${rooms.join(', ')}'}',
          ),
          if (widget.onConvert != null && !widget.selecting) ...[
            SizedBox(height: 16.h),
            AppButton(
              key: Key('convert-${e['id']}'),
              height: 40,
              width: double.infinity,
              title: 'Chuyển thành báo giá',
              isLoading: _converting,
              onPressed: _convert,
              prefixIcon: Icon(Icons.swap_horiz_rounded, color: Colors.white, size: 18.sp),
              spacing: 8,
            ),
          ],
        ],
      ),
    );
  }
}
