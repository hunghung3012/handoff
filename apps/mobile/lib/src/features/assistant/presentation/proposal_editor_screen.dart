import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:pull_down_button/pull_down_button.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/result/result.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../catalog/domain/material.dart';
import '../../catalog/presentation/material_picker_screen.dart';
import '../../estimates/data/estimates_repository.dart' show EstimatesRepository;
import '../../rooms/data/rooms_repository.dart';
import '../../rooms/domain/room.dart';
import '../domain/assistant.dart';

/// C5: xem / sửa danh sách vật liệu AI đề xuất (app cũ: màn Review estimate từ thẻ kết quả trong chat): đổi sản phẩm
/// (màn chọn vật liệu C1 hoặc phương án thay thế AI đưa), xoá, thêm dòng. Trả [ProposalEditorResult]: "Lưu" chỉ lưu;
/// thanh dưới: "Áp vào dự toán", "Chốt gửi khách", "Tạo ảnh minh hoạ" (gateway kiểm lại, đánh dấu dòng thợ sửa).
class ProposalEditorScreen extends StatefulWidget {
  const ProposalEditorScreen({
    super.key,
    required this.projectId,
    required this.lines,
    this.readOnly = false,
    this.showActions = false,
    this.pick,
    this.refs,
  });
  final String projectId;
  final List<ProposalLine> lines;
  final bool readOnly;

  /// Hiện thanh hành động dưới (mở từ chat): áp vào dự toán / chốt gửi khách / tạo ảnh.
  final bool showActions;

  /// Test truyền hàm giả; mặc định màn chọn vật liệu.
  final Future<MaterialItem?> Function(BuildContext context, String resourceId, MaterialItem? current)? pick;

  /// Test truyền sẵn (khu vực, công việc theo 'surface:work', tên nhóm theo resourceId); mặc định tải từ gateway.
  final (List<Room>, Map<String, Json>, Map<String, String>)? refs;

  @override
  State<ProposalEditorScreen> createState() => _ProposalEditorScreenState();
}

class _ProposalEditorScreenState extends State<ProposalEditorScreen> {
  late final List<ProposalLine> _lines = [...widget.lines];
  bool _dirty = false;

  /// Tên công việc theo 'surface:work' và tên nhóm vật liệu theo resourceId (để hiển thị + thêm dòng).
  Map<String, Json> _works = {};
  Map<String, String> _resourceNames = {};
  List<Room> _rooms = const [];
  String? _region;

  @override
  void initState() {
    super.initState();
    if (widget.refs case (final rooms, final works, final names)) {
      _rooms = rooms;
      _works = works;
      _resourceNames = names;
    } else if (!widget.readOnly) {
      _loadRefs();
    }
  }

  Future<void> _loadRefs() async {
    final (w, c, r) = await (
      getIt<EstimatesRepository>().catalog(widget.projectId),
      getIt<CatalogRepository>().categories(),
      getIt<RoomsRepository>().list(widget.projectId),
    ).wait;
    if (!mounted) return;
    setState(() {
      if (w case Ok(:final value)) {
        _region = value['region'] as String?;
        _works = {for (final x in (value['items'] as List).cast<Json>()) '${x['surface']}:${x['work']}': x};
      }
      if (c case Ok(:final value)) {
        _resourceNames = {
          for (final x in value)
            if (x.resourceId != null) x.resourceId!: x.name,
        };
      }
      if (r case Ok(:final value)) _rooms = value;
    });
  }

  String _workName(ProposalLine l) {
    final w = _works['${l.surface}:${l.work}'];
    return (w?['label'] ?? w?['normName'] ?? l.work) as String;
  }

  Future<MaterialItem?> _pick(String resourceId, MaterialItem? current) =>
      widget.pick?.call(context, resourceId, current) ??
      pickMaterial(context, resourceId: resourceId, region: _region, current: current, title: _resourceNames[resourceId]);

  Future<void> _change(int i) async {
    final l = _lines[i];
    final m = await _pick(l.resourceId, l.material);
    if (m == null || !mounted) return;
    setState(() {
      _lines[i] = l.withMaterial(m);
      _dirty = true;
    });
  }

  Future<void> _add() async {
    final picked = await showDialog<(Room, Json, String)>(
      context: context,
      builder: (_) => _AddLineDialog(rooms: _rooms, works: _works.values.toList(), resourceNames: _resourceNames),
    );
    if (picked == null || !mounted) return;
    final (room, w, rid) = picked;
    final m = await _pick(rid, null);
    if (m == null || !mounted) return;
    final line = ProposalLine(
      roomId: room.id,
      room: room.name,
      surface: w['surface'] as String,
      work: w['work'] as String,
      resourceId: rid,
    ).withMaterial(m);
    setState(() {
      _lines.removeWhere((x) => x.key == line.key);
      _lines.add(line);
      _dirty = true;
    });
  }

  /// Nhóm đang mở (khoá = khu vực · bề mặt · công việc). Mặc định mở nhóm đầu, như app cũ bấm để xổ.
  final Set<String> _open = {};
  bool _openedFirst = false;

  String _groupKey(ProposalLine l) => '${l.roomId}:${l.surface}:${l.work}';

  @override
  Widget build(BuildContext context) {
    // Nhóm theo hạng mục (app cũ: category → items).
    final groups = <String, List<(int, ProposalLine)>>{};
    for (final (i, l) in _lines.indexed) {
      groups.putIfAbsent(_groupKey(l), () => []).add((i, l));
    }
    if (!_openedFirst && groups.isNotEmpty) {
      _openedFirst = true;
      _open.add(groups.keys.first);
    }
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        var leave = false;
        await showDialog<void>(
          context: context,
          builder: (_) => AppCupertinoAlertDialog(
            title: 'Bỏ thay đổi?',
            content: 'Các sửa đổi chưa lưu sẽ mất.',
            submitButtonTitle: 'Bỏ',
            onSubmit: () => leave = true,
          ),
        );
        if (leave && context.mounted) {
          setState(() => _dirty = false);
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppPageHeader(
          title: widget.readOnly ? 'Vật liệu đề xuất' : 'Xem & sửa vật liệu',
          actions: [
            if (!widget.readOnly)
              AppButton(
                key: const Key('proposal-save'),
                width: 70,
                height: 35,
                title: 'Lưu',
                buttonType: ButtonType.outline,
                isButtonDisabled: !_dirty,
                onPressed: () => _done(ProposalAction.save),
              ),
          ],
        ),
        bottomNavigationBar: widget.readOnly || !widget.showActions || _lines.isEmpty ? null : _actions(),
        body: ListView(
          padding: EdgeInsets.fromLTRB(20.w, 8.h, 20.w, 24.h),
          children: [
            AppText(
              'Giá theo catalog (chưa VAT), chỉ để tham khảo; tiền dự toán do hệ thống định mức tính.',
              fontSize: 12,
              textColor: ColorName.gray77,
              textAlign: TextAlign.left,
              maxLines: 2,
            ),
            if (!widget.readOnly)
              Padding(
                padding: EdgeInsets.only(top: 12.h, bottom: 4.h),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: AppButton(
                    key: const Key('proposal-add'),
                    width: 170,
                    height: 35,
                    spacing: 8,
                    prefixIcon: Icon(Icons.add, size: 22.sp, color: ColorName.primary),
                    buttonType: ButtonType.outline,
                    title: 'Thêm vật liệu',
                    isButtonDisabled: _rooms.isEmpty,
                    onPressed: _add,
                  ),
                ),
              ),
            SizedBox(height: 8.h),
            const Divider(color: ColorName.whiteEE, height: 1),
            if (_lines.isEmpty)
              AppText(
                'Chưa có vật liệu nào.',
                textColor: ColorName.gray77,
                padding: EdgeInsets.symmetric(vertical: 32.h),
              ),
            for (final e in groups.entries) _group(e.key, e.value),
          ],
        ),
      ),
    );
  }

  /// 1 nhóm xổ xuống (app cũ: CategoryCard): khu vực · bề mặt · công việc, số vật liệu, mũi tên.
  Widget _group(String key, List<(int, ProposalLine)> items) {
    final first = items.first.$2;
    final open = _open.contains(key);
    return Column(
      key: Key('group-$key'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () => setState(() => open ? _open.remove(key) : _open.add(key)),
          borderRadius: BorderRadius.circular(8.r),
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 14.h),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppText(
                        '${first.room ?? first.roomId} · ${surfaceVi[first.surface]} · ${_workName(first)}',
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        textColor: ColorName.black07,
                        textAlign: TextAlign.left,
                        maxLines: 3,
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 8.w),
                AppText('${items.length} vật liệu', fontSize: 13, textColor: ColorName.gray55),
                SizedBox(width: 8.w),
                AnimatedRotation(
                  turns: open ? 0 : -0.25,
                  duration: const Duration(milliseconds: 200),
                  child: Icon(Icons.expand_more_rounded, size: 20.sp, color: ColorName.gray55),
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeInOut,
          child: open
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (i, l) in items) _line(i, l),
                    SizedBox(height: 4.h),
                  ],
                )
              : const SizedBox.shrink(),
        ),
        const Divider(color: ColorName.whiteEE, height: 1),
      ],
    );
  }

  /// Trả kết quả và đóng màn (PopScope cho qua vì đã quyết định).
  void _done(ProposalAction action) {
    final changed = _dirty;
    setState(() => _dirty = false);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => Navigator.of(context).pop(ProposalEditorResult(_lines, action, changed: changed)),
    );
  }

  /// Thanh dưới (app cũ: nút "Create estimate" ở màn Review).
  Widget _actions() => Container(
    padding: EdgeInsets.fromLTRB(16, 10, 16, 10 + MediaQuery.of(context).padding.bottom),
    decoration: BoxDecoration(
      color: Colors.white,
      border: const Border(top: BorderSide(color: ColorName.whiteEE)),
      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 8, offset: const Offset(0, -2))],
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppButton(
          key: const Key('apply-estimate'),
          height: 44,
          title: 'Áp vào dự toán (${_lines.length})',
          prefixIcon: const Icon(Icons.playlist_add_check, color: Colors.white, size: 20),
          onPressed: () => _done(ProposalAction.apply),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: AppButton(
                key: const Key('finalize'),
                height: 40,
                title: 'Chốt gửi khách',
                buttonType: ButtonType.outline,
                onPressed: () => _done(ProposalAction.finalize),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: AppButton(
                key: const Key('make-image'),
                height: 40,
                title: 'Tạo ảnh minh hoạ',
                buttonType: ButtonType.outline,
                onPressed: () => _done(ProposalAction.image),
              ),
            ),
          ],
        ),
      ],
    ),
  );

  /// 1 dòng vật liệu (app cũ: ItemCard nền xám): nhóm vật liệu · sản phẩm, giá catalog + nguồn, lý do AI, ⋮ Đổi / Xoá.
  Widget _line(int i, ProposalLine l) {
    final m = l.material;
    return Container(
      key: Key('line-${l.key}'),
      decoration: const BoxDecoration(color: ColorName.whiteEE),
      margin: EdgeInsets.only(bottom: 2.h),
      padding: EdgeInsets.symmetric(vertical: 8.h).copyWith(left: 12.w),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: AppText(
                        _resourceNames[l.resourceId] ?? l.resourceId,
                        fontSize: 12,
                        textColor: ColorName.gray55,
                        textAlign: TextAlign.left,
                        maxLines: 1,
                      ),
                    ),
                    SizedBox(width: 6.w),
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 1.h),
                      decoration: BoxDecoration(
                        color: (l.editedByUser ? Colors.green : ColorName.primary).withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(10.r),
                      ),
                      child: AppText(
                        l.editedByUser ? 'Thợ chọn' : 'AI gợi ý',
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        textColor: l.editedByUser ? Colors.green.shade700 : ColorName.primary,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 2.h),
                AppText(
                  m?.name ?? '(vật liệu không còn trong catalog)',
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  textColor: ColorName.black07,
                  textAlign: TextAlign.left,
                  maxLines: 2,
                ),
                if (m != null) ...[
                  SizedBox(height: 2.h),
                  AppText(
                    [
                      if (m.subtitle.isNotEmpty) m.subtitle,
                      if (m.unitPrice != null) '${vnd(m.unitPrice!)}/${m.unit}',
                      m.sourceLabel,
                    ].join(' · '),
                    fontSize: 12,
                    textColor: ColorName.gray55,
                    textAlign: TextAlign.left,
                    maxLines: 2,
                  ),
                ],
                if (l.reason != null && !l.editedByUser)
                  AppText(
                    'Lý do: ${l.reason}',
                    fontSize: 11,
                    fontStyle: FontStyle.italic,
                    textColor: ColorName.gray77,
                    textAlign: TextAlign.left,
                    maxLines: 3,
                    padding: EdgeInsets.only(top: 2.h),
                  ),
              ],
            ),
          ),
          if (!widget.readOnly)
            PullDownButton(
              itemBuilder: (_) => [
                PullDownMenuItem(
                  key: Key('change-${l.key}'),
                  onTap: () => _change(i),
                  title: 'Đổi sản phẩm',
                  icon: CupertinoIcons.arrow_right_arrow_left,
                ),
                for (final a in l.alternatives)
                  PullDownMenuItem(
                    onTap: () => setState(() {
                      _lines[i] = l.withMaterial(a);
                      _dirty = true;
                    }),
                    title: 'Đổi: ${a.name}',
                    icon: CupertinoIcons.sparkles,
                  ),
                PullDownMenuItem(
                  key: Key('remove-${l.key}'),
                  onTap: () => setState(() {
                    _lines.removeAt(i);
                    _dirty = true;
                  }),
                  title: 'Xoá',
                  isDestructive: true,
                  icon: CupertinoIcons.delete,
                ),
              ],
              buttonBuilder: (_, show) => GestureDetector(
                key: Key('menu-${l.key}'),
                onTap: show,
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 4.h),
                  child: Icon(Icons.more_vert_outlined, size: 20.sp, color: ColorName.gray55),
                ),
              ),
            )
          else
            SizedBox(width: 12.w),
        ],
      ),
    );
  }
}

class _AddLineDialog extends StatefulWidget {
  const _AddLineDialog({required this.rooms, required this.works, required this.resourceNames});
  final List<Room> rooms;
  final List<Json> works;
  final Map<String, String> resourceNames;
  @override
  State<_AddLineDialog> createState() => _AddLineDialogState();
}

class _AddLineDialogState extends State<_AddLineDialog> {
  late Room _room = widget.rooms.first;
  Json? _work;
  String? _resource;

  List<String> get _resources => [
    for (final m in (_work?['materials'] as List? ?? const []).cast<Json>()) m['id'] as String,
  ];

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Thêm vật liệu'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: UIConst.fieldGap,
      children: [
        DropdownButtonFormField<Room>(
          initialValue: _room,
          decoration: const InputDecoration(labelText: 'Khu vực'),
          items: [for (final r in widget.rooms) DropdownMenuItem(value: r, child: Text(r.name))],
          onChanged: (r) => setState(() => _room = r ?? _room),
        ),
        DropdownButtonFormField<Json>(
          initialValue: _work,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Công việc'),
          items: [
            for (final w in widget.works)
              DropdownMenuItem(
                value: w,
                child: Text(
                  '${surfaceVi[w['surface']]}: ${w['label'] ?? w['normName']}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (w) => setState(() {
            _work = w;
            _resource = _resources.isEmpty ? null : _resources.first;
          }),
        ),
        if (_work != null)
          DropdownButtonFormField<String>(
            initialValue: _resource,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Vật liệu thay'),
            items: [for (final r in _resources) DropdownMenuItem(value: r, child: Text(widget.resourceNames[r] ?? r))],
            onChanged: (r) => setState(() => _resource = r),
          ),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
      FilledButton(
        onPressed: _work == null || _resource == null
            ? null
            : () => Navigator.pop(context, (_room, _work!, _resource!)),
        child: const Text('Chọn sản phẩm'),
      ),
    ],
  );
}
