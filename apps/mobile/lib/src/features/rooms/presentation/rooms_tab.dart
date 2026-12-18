import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:image_picker/image_picker.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/i18n/labels.dart';
import '../../../core/photos/project_photos_repository.dart';
import '../../../core/result/result.dart';
import '../../previews/presentation/preview_screen.dart';
import '../../room_conditions/data/room_conditions_repository.dart';
import '../../room_conditions/domain/room_condition.dart';
import '../../room_conditions/presentation/room_condition_tile.dart';
import '../data/rooms_repository.dart';
import '../domain/room.dart';

/// B1–B5: phòng của dự án. Thợ: thêm phòng, đo bằng ảnh (MoGe-2) hoặc nhập tay, xác nhận số đo.
class RoomsTab extends StatefulWidget {
  const RoomsTab({super.key, required this.projectId, required this.canEdit});
  final String projectId;
  final bool canEdit;

  @override
  State<RoomsTab> createState() => _RoomsTabState();
}

class _RoomsTabState extends State<RoomsTab> {
  final _repo = getIt<RoomsRepository>();

  /// Khu vực + ảnh (tải song song; có cache: quay lại tab hiện ngay rồi làm mới nền).
  late final _loader = AsyncLoader<({List<Room> rooms, List<PhotoRef> photos})>(
    _fetch,
    cacheKey: 'rooms:${widget.projectId}',
    cache: getIt<SwrCache>(),
    tasks: getIt<BackgroundTasks>(),
    label: 'Tải khu vực',
  );
  List<Room> get _rooms => _loader.data?.rooms ?? const [];
  /// Chỉ ảnh đo khu vực (kind 'measure'): ảnh tình trạng tường ('survey', chụp cận chỗ hư) và ảnh xem trước ('preview')
  /// không vào dải ảnh của thẻ, cũng không làm ảnh nguồn cho Xem trước vật liệu.
  List<PhotoRef> get _roomPhotos => [for (final p in _loader.data?.photos ?? const <PhotoRef>[]) if (p.kind == 'measure') p];
  Timer? _poll;
  Map<String, RoomCondition> _conds = {};
  Timer? _condPoll;

  @override
  void initState() {
    super.initState();
    _load();
    _loadConditions();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _condPoll?.cancel();
    _loader.dispose();
    super.dispose();
  }

  Future<Result<({List<Room> rooms, List<PhotoRef> photos})>> _fetch() async {
    final (r, ph) = await (_repo.list(widget.projectId), _repo.photos(widget.projectId, kind: 'measure')).wait;
    return switch (r) {
      Ok(:final value) => Ok((rooms: value, photos: ph is Ok<List<PhotoRef>> ? ph.value : const <PhotoRef>[])),
      Err(:final error) => Err(error),
    };
  }

  Future<void> _load() async {
    await _loader.load();
    if (!mounted) return;
    // Còn số đo đang chạy (MoGe CPU ~1–2 phút) → hỏi lại sau 3 giây.
    _poll?.cancel();
    if (_rooms.any((x) => x.latest?.isProcessing ?? false)) {
      _poll = Timer(const Duration(seconds: 3), _load);
    }
  }

  /// B6 [3.2]: tải tình trạng tường song song với khu vực, tự hỏi lại mỗi 2s khi còn phòng đang phân tích.
  Future<void> _loadConditions() async {
    if (!getIt.isRegistered<RoomConditionsRepository>()) return;
    final res = await getIt<RoomConditionsRepository>().list(widget.projectId);
    if (!mounted) return;
    if (res case Ok(:final value)) {
      setState(() => _conds = {for (final c in value) c.roomId: c});
    }
    _condPoll?.cancel();
    if (_conds.values.any((c) => c.progress.running)) {
      _condPoll = Timer(const Duration(seconds: 2), _loadConditions);
    }
  }

  /// B6 [3.2]: mở trang tình trạng tường của phòng (ảnh kind 'survey'), quay về thì tải lại.
  Future<void> _openCondition(Room r) async {
    final photos = getIt<ProjectPhotosRepository>();
    await openRoomCondition(
      context,
      repo: getIt<RoomConditionsRepository>(),
      projectId: widget.projectId,
      roomId: r.id,
      roomName: r.name,
      current: _conds[r.id],
      canEdit: widget.canEdit,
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
    if (!mounted) return;
    await (_loadConditions(), _load()).wait;
  }

  void _toast(String m) => context.toast(m);

  Future<void> _after<T>(Result<T> r, [String? ok]) async {
    if (!mounted) return;
    r.when(ok: (_) => ok != null ? _toast(ok) : null, err: (e) => _toast(e.message));
    await _load();
  }

  Future<void> _addRoom() async {
    final v = await showDialog<(String, String)>(context: context, builder: (_) => const _AreaDialog());
    if (v == null || v.$1.isEmpty) return;
    await _after(await _repo.add(widget.projectId, v.$1, v.$2));
  }

  Future<void> _editRoom(Room r) async {
    final v = await showDialog<(String, String)>(context: context, builder: (_) => _AreaDialog(room: r));
    if (v == null || v.$1.isEmpty) return;
    await _after(await _repo.update(widget.projectId, r.id, name: v.$1, kind: v.$2));
  }

  Future<void> _manual(Room room) async {
    final v = await showDialog<List<String>>(
      context: context,
      builder: (_) => const _DimsDialog(title: 'Nhập số đo tay (m)'),
    );
    if (v == null) return;
    await _after(await _repo.addManual(widget.projectId, room.id, lengthM: v[0], widthM: v[1], heightM: v[2]),
        'Đã lưu, bấm Xác nhận để dùng');
  }

  Future<void> _photos(Room room) async {
    final req = await showDialog<_PhotoRequest>(context: context, builder: (_) => const _PhotoDialog());
    if (req == null) return;
    final tasks = getIt<BackgroundTasks>();
    // 1) Tải ảnh (common/upload): mỗi ảnh 1 request → % từng ảnh, huỷ / thử lại từng ảnh; thanh trên cùng hiện % tổng.
    final upload = UploadController<PhotoRef>(
      tasks: tasks,
      upload: (f, onProgress, cancel) async => switch (await _repo.uploadPhotos(
        widget.projectId,
        kind: 'measure',
        roomId: room.id,
        files: [(f.bytes, f.name)],
        onProgress: onProgress,
        cancelToken: cancel,
      )) {
        Ok(:final value) => Ok(value.first),
        Err(:final error) => Err(error),
      },
    );
    // 2) Đủ 2 ảnh (kể cả sau khi Thử lại 1 ảnh lỗi) → AI đo.
    var measuring = false;
    void maybeMeasure() {
      if (measuring || upload.busy || upload.doneCount < 2) return;
      measuring = true;
      upload.removeListener(maybeMeasure);
      _measure(room, req, upload.results.take(2).toList());
    }

    upload.addListener(maybeMeasure);
    if (mounted) unawaited(showUploadSheet(context, upload, title: 'Ảnh đo "${room.name}"', retryLabel: 'Tải lại ảnh đo'));
    await upload.start(
      [for (final (b, name) in req.photos) UploadFile(name, b)],
      label: 'Tải ${req.photos.length} ảnh đo',
      success: (v) => 'Đã tải lên ${v.length} ảnh, AI bắt đầu đo',
    );
    maybeMeasure();
  }

  /// AI đo (~1–2 phút): tác vụ nền chạy tới khi job xong kể cả khi rời màn này; xong thì báo.
  Future<void> _measure(Room room, _PhotoRequest req, List<PhotoRef> photos) async {
    unawaited(getIt<BackgroundTasks>()
        .run(
          'Đo "${room.name}" bằng ảnh',
          (_) async => switch (await _repo.measureFromPhotos(
            widget.projectId,
            room.id,
            photoIds: [for (final p in photos) p.id],
            markerMm: req.markerMm,
            knownLengthM: req.knownLengthM,
            knownSide: req.knownSide,
          )) {
            Ok(value: final m) => await _repo.waitMeasured(m.id),
            final Err<Measurement> e => e,
          },
          success: (m) => 'Đo xong "${room.name}": ${m.dims}. Bấm Xác nhận để dùng',
          retryable: false,
        )
        .then((_) {
      if (mounted) _load();
    }));
    // Hiện trạng thái "đang đo" ngay (thẻ khu vực tự hỏi lại mỗi 3 giây).
    await Future<void>.delayed(const Duration(seconds: 1));
    if (mounted) await _load();
  }

  Future<void> _preview(Room r) => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => PreviewScreen(
          projectId: widget.projectId,
          room: r,
          photos: [for (final p in _roomPhotos) if (p.roomId == r.id) p],
        ),
      ));

  Future<void> _confirm(Measurement m) async {
    final v = await showDialog<_ConfirmResult>(context: context, builder: (_) => _ConfirmDialog(m: m));
    if (v == null) return;
    await _after(
      await _repo.confirm(m.id, lengthM: v.dims[0], widthM: v.dims[1], heightM: v.dims[2], openings: v.openings),
      'Đã xác nhận số đo',
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: AsyncView(
          loader: _loader,
          skeleton: const SkeletonList.cards(lines: 2, thumbs: true),
          isEmpty: (d) => d.rooms.isEmpty,
          empty: EmptyState(
            message: L.noAreas,
            icon: Icons.meeting_room_outlined,
            actionLabel: widget.canEdit ? L.addArea : null,
            onAction: widget.canEdit ? _addRoom : null,
          ),
          builder: (_, _) => ListView(padding: const EdgeInsets.only(bottom: 80), children: [
            for (final r in _rooms) _roomCard(r),
          ]),
        ),
        floatingActionButton: widget.canEdit
            ? FloatingActionButton.extended(
                heroTag: 'fab-rooms',
                onPressed: _addRoom, icon: const Icon(Icons.add), label: const Text(L.addArea))
            : null,
      );

  Widget _roomCard(Room r) {
    final cur = r.measurement;
    final last = r.latest;
    final pending = last != null && last.id != cur?.id ? last : null;
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(r.name, style: Theme.of(context).textTheme.titleMedium)),
            Chip(label: Text(L.areaKinds[r.kind] ?? r.kind), visualDensity: VisualDensity.compact),
            if (widget.canEdit)
              IconButton(tooltip: 'Sửa', icon: const Icon(Icons.edit_outlined, size: 18), onPressed: () => _editRoom(r)),
          ]),
          const SizedBox(height: 4),
          if (_roomPhotos.any((p) => p.roomId == r.id))
            SizedBox(
              height: 72,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final p in _roomPhotos.where((p) => p.roomId == r.id))
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.network(p.thumbUrl, width: 72, height: 72, fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const SizedBox(width: 72, child: Icon(Icons.broken_image_outlined))),
                    ),
                  ),
              ]),
            ),
          if (cur == null) const Text('Chưa có số đo xác nhận'),
          if (cur != null) ...[
            Text('Đã xác nhận: ${cur.dims}'),
            if (cur.areas != null)
              Text('Sàn ${cur.areas!['floorM2']} m² · Trần ${cur.areas!['ceilingM2']} m² · '
                  'Tường ${cur.areas!['wallNetM2']} m² (đã trừ cửa ${cur.areas!['openingsM2']} m²)'),
          ],
          if (pending != null) ...[
            const Divider(),
            if (pending.isProcessing)
              const Row(children: [
                SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                SizedBox(width: 8),
                Text('AI đang đo từ ảnh…'),
              ]),
            if (pending.status == 'failed') Text('Đo lỗi: ${pending.error}', style: const TextStyle(color: Colors.red)),
            if (pending.awaitingConfirmation) ...[
              Text('Chờ xác nhận (${pending.source == 'photo' ? 'AI' : 'nhập tay'}): ${pending.dims}'),
              if (pending.ai != null)
                Text('Sai số ước tính ±${pending.ai!['errorPct']}% · ${pending.ai!['scaleHow'] ?? 'không có thang đo'}',
                    style: Theme.of(context).textTheme.bodySmall),
              if (widget.canEdit)
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(onPressed: () => _confirm(pending), child: const Text('Kiểm tra + xác nhận')),
                ),
            ],
          ],
          if (getIt.isRegistered<RoomConditionsRepository>() &&
              ((_conds[r.id] != null && !_conds[r.id]!.empty) || widget.canEdit)) ...[
            const Divider(height: 16),
            RoomConditionTile(
              key: Key('room-condition-${r.id}'),
              name: r.name,
              cond: _conds[r.id],
              canEdit: widget.canEdit,
              showName: false,
              onTap: () => _openCondition(r),
            ),
          ],
          /// UI [2]: căn hàng thao tác với lề trái nội dung thẻ.
          Wrap(spacing: 12.w, children: [
            if (widget.canEdit) ...[
              TextButton.icon(
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: Size(0, 36.h),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => _photos(r), icon: const Icon(Icons.photo_camera_outlined), label: const Text('Đo bằng ảnh')),
              TextButton.icon(
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: Size(0, 36.h),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () => _manual(r), icon: const Icon(Icons.straighten), label: const Text('Nhập tay'),
              ),
            ],
            // C3: thợ và khách đều thử vật liệu được (chỉ để xem).
            if (_roomPhotos.any((p) => p.roomId == r.id))
              TextButton.icon(
                key: Key('preview-${r.id}'),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: Size(0, 36.h),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () => _preview(r),
                icon: const Icon(Icons.auto_fix_high),
                label: const Text('Xem trước vật liệu'),
              ),
          ]),
        ]),
      ),
    );
  }
}


class _DimsDialog extends StatefulWidget {
  const _DimsDialog({required this.title});
  final String title;
  @override
  State<_DimsDialog> createState() => _DimsDialogState();
}

class _DimsDialogState extends State<_DimsDialog> {
  final _c = [for (var i = 0; i < 3; i++) TextEditingController()];
  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: _DimsFields(controllers: _c),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(context, [for (final c in _c) c.text.trim()]), child: const Text('Lưu')),
        ],
      );
}

class _DimsFields extends StatelessWidget {
  const _DimsFields({required this.controllers});
  final List<TextEditingController> controllers;
  @override
  Widget build(BuildContext context) => Row(spacing: UIConst.fieldGap, children: [
        for (final (i, label) in const ['Dài', 'Rộng', 'Cao'].indexed) ...[
          Expanded(
            child: TextField(
              controller: controllers[i],
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: '$label (m)'),
            ),
          ),
        ],
      ]);
}

class _PhotoRequest {
  const _PhotoRequest(this.photos, {this.markerMm, this.knownLengthM, this.knownSide = 'dai'});

  /// (bytes, tên file)
  final List<(Uint8List, String)> photos;
  final double? markerMm;
  final double? knownLengthM;
  final String knownSide;
}

/// Giao thức chụp: 2 ảnh VUÔNG GÓC (mỗi ảnh nhìn thẳng 1 bức tường khác hướng), thấy sàn + trần,
/// có marker ArUco A4 (15 cm) trong ảnh hoặc biết 1 cạnh đo bằng thước.
class _PhotoDialog extends StatefulWidget {
  const _PhotoDialog();
  @override
  State<_PhotoDialog> createState() => _PhotoDialogState();
}

class _PhotoDialogState extends State<_PhotoDialog> {
  final _photos = <(Uint8List, String, String)>[];
  bool _useMarker = true;
  final _marker = TextEditingController(text: '150');
  final _known = TextEditingController();
  String _side = 'dai';

  Future<void> _pick() async {
    final files = await ImagePicker().pickMultiImage(limit: 2, requestFullMetadata: true);
    for (final f in files.take(2 - _photos.length)) {
      _photos.add((await f.readAsBytes(), f.mimeType ?? _mime(f.name), f.name));
    }
    setState(() {});
  }

  static String _mime(String name) {
    final n = name.toLowerCase();
    if (n.endsWith('.heic') || n.endsWith('.heif')) return 'image/heic';
    if (n.endsWith('.png')) return 'image/png';
    return 'image/jpeg';
  }

  double? _num(TextEditingController c) => double.tryParse(c.text.trim().replaceAll(',', '.'));

  @override
  Widget build(BuildContext context) {
    final scaleOk = _useMarker ? (_num(_marker) ?? 0) > 0 : (_num(_known) ?? 0) > 0;
    return AlertDialog(
      title: Text('Đo ${L.areaLower} bằng 2 ảnh'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Chụp 2 ảnh vuông góc (mỗi ảnh nhìn thẳng 1 bức tường khác hướng), thấy cả sàn và trần.'),
          const SizedBox(height: 8),
          for (final p in _photos) ListTile(dense: true, leading: const Icon(Icons.image_outlined), title: Text(p.$3)),
          if (_photos.length < 2)
            OutlinedButton.icon(
                onPressed: _pick, icon: const Icon(Icons.add_photo_alternate_outlined), label: Text('Chọn ảnh (${_photos.length}/2)')),
          const Divider(),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('Marker A4')),
              ButtonSegment(value: false, label: Text('Biết 1 cạnh')),
            ],
            selected: {_useMarker},
            onSelectionChanged: (s) => setState(() => _useMarker = s.first),
          ),
          if (_useMarker)
            TextField(
              controller: _marker,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Cạnh ô đen marker (mm)'),
            )
          else
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _known,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'Số đo thước (m)'),
                ),
              ),
              const SizedBox(width: 8),
              DropdownButton<String>(
                value: _side,
                items: const [
                  DropdownMenuItem(value: 'dai', child: Text('cạnh dài')),
                  DropdownMenuItem(value: 'rong', child: Text('cạnh rộng')),
                  DropdownMenuItem(value: 'cao', child: Text('chiều cao')),
                ],
                onChanged: (v) => setState(() => _side = v ?? _side),
              ),
            ]),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
        FilledButton(
          onPressed: _photos.length == 2 && scaleOk
              ? () => Navigator.pop(
                    context,
                    _PhotoRequest(
                      [for (final p in _photos) (p.$1, p.$3)],
                      markerMm: _useMarker ? _num(_marker) : null,
                      knownLengthM: _useMarker ? null : _num(_known),
                      knownSide: _side,
                    ),
                  )
              : null,
          child: const Text('Gửi đo'),
        ),
      ],
    );
  }
}

class _ConfirmResult {
  const _ConfirmResult(this.dims, this.openings);
  final List<String> dims;
  final List<Opening> openings;
}

/// B4 + B5: thợ kiểm tra số AI, sửa nếu cần, nhập cửa đi/cửa sổ để trừ diện tích tường.
class _ConfirmDialog extends StatefulWidget {
  const _ConfirmDialog({required this.m});
  final Measurement m;
  @override
  State<_ConfirmDialog> createState() => _ConfirmDialogState();
}

class _ConfirmDialogState extends State<_ConfirmDialog> {
  late final _dims = [
    for (final v in [widget.m.lengthM, widget.m.widthM, widget.m.heightM]) TextEditingController(text: v ?? ''),
  ];
  late final List<Opening> _openings = [...widget.m.openings];

  Future<void> _addOpening() async {
    final c = [TextEditingController(text: 'cửa đi'), TextEditingController(), TextEditingController(), TextEditingController(text: '1')];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Thêm cửa'),
        content: Column(mainAxisSize: MainAxisSize.min, spacing: UIConst.fieldGap, children: [
          TextField(controller: c[0], decoration: const InputDecoration(labelText: 'Tên (cửa đi, cửa sổ…)')),
          TextField(controller: c[1], decoration: const InputDecoration(labelText: 'Rộng (m)')),
          TextField(controller: c[2], decoration: const InputDecoration(labelText: 'Cao (m)')),
          TextField(controller: c[3], decoration: const InputDecoration(labelText: 'Số lượng')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Thêm')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _openings.add(Opening(
          name: c[0].text.trim(),
          widthM: c[1].text.trim().replaceAll(',', '.'),
          heightM: c[2].text.trim().replaceAll(',', '.'),
          count: int.tryParse(c[3].text.trim()) ?? 1,
        )));
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    return AlertDialog(
      title: const Text('Xác nhận số đo'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (m.ai != null) ...[
            Text('AI đo: ${m.ai!['lengthM']} × ${m.ai!['widthM']} × ${m.ai!['heightM']} m (±${m.ai!['errorPct']}%)'),
            for (final n in m.notes) Text('• $n', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            const Text('Sửa lại nếu đo thước thấy khác:'),
          ],
          _DimsFields(controllers: _dims),
          const SizedBox(height: 12),
          Text('Cửa đi / cửa sổ (trừ khỏi tường)', style: Theme.of(context).textTheme.titleSmall),
          for (final (i, o) in _openings.indexed)
            ListTile(
              dense: true,
              title: Text('${o.name}: ${o.widthM} × ${o.heightM} m × ${o.count}'),
              trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _openings.removeAt(i))),
            ),
          TextButton.icon(onPressed: _addOpening, icon: const Icon(Icons.add), label: const Text('Thêm cửa')),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
        FilledButton(
          onPressed: () => Navigator.pop(context, _ConfirmResult([for (final c in _dims) c.text.trim()], _openings)),
          child: const Text('Xác nhận'),
        ),
      ],
    );
  }
}

/// Thêm / sửa khu vực: tên + loại.
class _AreaDialog extends StatefulWidget {
  const _AreaDialog({this.room});
  final Room? room;
  @override
  State<_AreaDialog> createState() => _AreaDialogState();
}

class _AreaDialogState extends State<_AreaDialog> {
  late final _name = TextEditingController(text: widget.room?.name ?? '');
  late String _kind = widget.room?.kind ?? 'bedroom';

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.room == null ? L.addArea : 'Sửa ${L.areaLower}'),
        content: Column(mainAxisSize: MainAxisSize.min, spacing: UIConst.fieldGap, children: [
          DropdownButtonFormField<String>(
            initialValue: _kind,
            decoration: const InputDecoration(labelText: L.areaKind),
            items: [for (final e in L.areaKinds.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => setState(() {
              // Tên đang trống hoặc đang là tên mặc định của loại cũ → gợi ý theo loại mới.
              if (_name.text.isEmpty || L.areaKinds.values.contains(_name.text)) _name.text = L.areaKinds[v] ?? '';
              _kind = v ?? _kind;
            }),
          ),
          TextField(controller: _name, autofocus: true, decoration: const InputDecoration(labelText: L.areaName)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(context, (_name.text.trim(), _kind)), child: const Text('Lưu')),
        ],
      );
}
