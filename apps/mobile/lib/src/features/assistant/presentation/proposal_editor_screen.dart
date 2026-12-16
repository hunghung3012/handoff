import 'package:flutter/material.dart';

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
        _works = {for (final x in (value['items'] as List).cast<Json>()) '${x['surface']}:${x['work']}': x};
      }
      if (c case Ok(:final value)) _resourceNames = {for (final x in value) if (x.resourceId != null) x.resourceId!: x.name};
      if (r case Ok(:final value)) _rooms = value;
    });
  }

  String _workName(ProposalLine l) {
    final w = _works['${l.surface}:${l.work}'];
    return (w?['label'] ?? w?['normName'] ?? l.work) as String;
  }

  Future<MaterialItem?> _pick(String resourceId, MaterialItem? current) =>
      widget.pick?.call(context, resourceId, current) ??
      pickMaterial(context, resourceId: resourceId, current: current, title: _resourceNames[resourceId]);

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
    final line = ProposalLine(roomId: room.id, room: room.name, surface: w['surface'] as String, work: w['work'] as String, resourceId: rid)
        .withMaterial(m);
    setState(() {
      _lines.removeWhere((x) => x.key == line.key);
      _lines.add(line);
      _dirty = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final byRoom = <String, List<(int, ProposalLine)>>{};
    for (final (i, l) in _lines.indexed) {
      byRoom.putIfAbsent(l.room ?? l.roomId, () => []).add((i, l));
    }
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Bỏ thay đổi?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Ở lại')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Bỏ')),
            ],
          ),
        );
        if ((leave ?? false) && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF8F8F8),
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
        floatingActionButton: widget.readOnly
            ? null
            : FloatingActionButton.extended(
                key: const Key('proposal-add'),
                heroTag: 'fab-proposal-add',
                onPressed: _rooms.isEmpty ? null : _add,
                icon: const Icon(Icons.add),
                label: const Text('Thêm vật liệu'),
              ),
        body: _lines.isEmpty
            ? const EmptyState(message: 'Chưa có vật liệu nào.', icon: Icons.inventory_2_outlined)
            : ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 96), children: [
                Text('Giá theo catalog (chưa VAT), chỉ để tham khảo; tiền dự toán do hệ thống định mức tính.',
                    style: Theme.of(context).textTheme.bodySmall),
                for (final e in byRoom.entries) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 4),
                    child: Text(e.key, style: Theme.of(context).textTheme.titleMedium),
                  ),
                  for (final (i, l) in e.value) _line(i, l),
                ],
              ]),
      ),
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
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          AppButton(
            key: const Key('apply-estimate'),
            height: 44,
            title: 'Áp vào dự toán (${_lines.length})',
            prefixIcon: const Icon(Icons.playlist_add_check, color: Colors.white, size: 20),
            onPressed: () => _done(ProposalAction.apply),
          ),
          const SizedBox(height: 8),
          Row(children: [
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
          ]),
        ]),
      );

  Widget _line(int i, ProposalLine l) {
    final m = l.material;
    return Card(
      key: Key('line-${l.key}'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text('${surfaceVi[l.surface]} · ${_workName(l)} · ${_resourceNames[l.resourceId] ?? l.resourceId}',
                  style: Theme.of(context).textTheme.bodySmall),
            ),
            Chip(
              visualDensity: VisualDensity.compact,
              label: Text(l.editedByUser ? 'Thợ chọn' : 'AI gợi ý', style: const TextStyle(fontSize: 11)),
            ),
          ]),
          Text(m?.name ?? '(vật liệu không còn trong catalog)', style: const TextStyle(fontWeight: FontWeight.w600)),
          if (m != null)
            Text([
              if (m.subtitle.isNotEmpty) m.subtitle,
              if (m.unitPrice != null) '${vnd(m.unitPrice!)}/${m.unit}',
              m.sourceLabel,
            ].join(' · '), style: Theme.of(context).textTheme.bodySmall),
          if (l.reason != null && !l.editedByUser) Text('Lý do: ${l.reason}', style: const TextStyle(fontStyle: FontStyle.italic)),
          if (!widget.readOnly) ...[
            if (l.alternatives.isNotEmpty)
              Wrap(spacing: 6, children: [
                for (final a in l.alternatives)
                  ActionChip(
                    label: Text('Đổi: ${a.name}', overflow: TextOverflow.ellipsis),
                    onPressed: () => setState(() {
                      _lines[i] = l.withMaterial(a);
                      _dirty = true;
                    }),
                  ),
              ]),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton.icon(key: Key('change-${l.key}'), onPressed: () => _change(i), icon: const Icon(Icons.swap_horiz), label: const Text('Đổi')),
              TextButton.icon(
                key: Key('remove-${l.key}'),
                onPressed: () => setState(() {
                  _lines.removeAt(i);
                  _dirty = true;
                }),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Xoá'),
              ),
            ]),
          ],
        ]),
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

  List<String> get _resources => [for (final m in (_work?['materials'] as List? ?? const []).cast<Json>()) m['id'] as String];

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Thêm vật liệu'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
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
                  child: Text('${surfaceVi[w['surface']]}: ${w['label'] ?? w['normName']}', overflow: TextOverflow.ellipsis),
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
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
          FilledButton(
            onPressed: _work == null || _resource == null ? null : () => Navigator.pop(context, (_room, _work!, _resource!)),
            child: const Text('Chọn sản phẩm'),
          ),
        ],
      );
}
