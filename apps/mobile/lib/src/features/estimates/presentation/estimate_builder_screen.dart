import 'package:flutter/material.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/result/result.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../catalog/domain/material.dart';
import '../../catalog/presentation/material_picker_screen.dart';
import '../../../core/i18n/labels.dart';
import '../../rooms/data/rooms_repository.dart';
import '../../rooms/domain/room.dart';
import '../data/estimates_repository.dart';
import '../../assistant/domain/assistant.dart';
import '../../assistant/presentation/assistant_chat_screen.dart' show openAssistantChat;

import 'estimates_tab.dart' show surfaceLabel;

/// C2 + D2 (thợ): màn lập dự toán mới — chọn công việc cho từng bề mặt của khu vực đã đo → estimator tính → lưu.
/// Logic giữ nguyên bản Handoff (chỉ chuyển từ tab sang màn riêng, đầu trang kiểu app cũ).
/// [assistantLines]: vật liệu chat AI đề xuất, chọn sẵn vào hạng mục khi mở. Lưu xong trả về dự toán vừa lưu.
class EstimateBuilderScreen extends StatefulWidget {
  const EstimateBuilderScreen({super.key, required this.projectId, this.assistantLines});
  final String projectId;
  final List<ProposalLine>? assistantLines;

  @override
  State<EstimateBuilderScreen> createState() => _EstimateBuilderScreenState();
}

class _EstimateBuilderScreenState extends State<EstimateBuilderScreen> {
  final _repo = getIt<EstimatesRepository>();

  /// Khu vực đã đo + công việc + dự toán đã lưu + nhóm vật liệu: 4 request chạy song song, có cache.
  late final _loader = AsyncLoader<_EstData>(
    _fetch,
    cacheKey: 'estimate-builder:${widget.projectId}',
    cache: getIt<SwrCache>(),
    tasks: getIt<BackgroundTasks>(),
    label: 'Tải dự toán',
  );
  List<Room> get _rooms => _loader.data?.rooms ?? const [];
  List<Json> get _works => _loader.data?.works ?? const [];
  final Map<String, EstimateSelection> _sel = {};

  /// C1: nhóm vật liệu theo tài nguyên định mức (tên nhóm + khoảng giá để so sánh).
  Map<String, MaterialCategory> get _catByResource => _loader.data?.cats ?? const {};

  /// Kết quả tính thử của từng hạng mục (estimator): chi phí + chênh so với trung vị khi đã chọn vật liệu.
  final Map<String, Json> _preview = {};
  final _markup = [
    TextEditingController(text: '10'),
    TextEditingController(text: '8'),
    TextEditingController(text: '10'),
  ];
  bool _busy = false;

  /// C4: tên phương án khi lưu.
  final _name = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load().then((_) {
      if (mounted && widget.assistantLines != null) _applyAssistant(widget.assistantLines!);
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _loader.dispose();
    super.dispose();
  }

  Future<Result<_EstData>> _fetch() async {
    final (rooms, cat, cats) = await (
      getIt<RoomsRepository>().list(widget.projectId),
      _repo.catalog(widget.projectId),
      getIt<CatalogRepository>().categories(),
    ).wait;
    final err = [rooms, cat].whereType<Err<Object?>>().firstOrNull;
    if (err != null) return Err(err.error);
    return Ok((
      rooms: [
        for (final r in (rooms as Ok<List<Room>>).value)
          if (r.measurement?.areas != null) r,
      ],
      works: [for (final w in (cat as Ok<Json>).value['items'] as List) w as Json],
      // Nhóm vật liệu lỗi thì chỉ mất phần chọn vật liệu, dự toán vẫn dùng được.
      cats: {
        if (cats case Ok(:final value))
          for (final c in value)
            if (c.resourceId != null) c.resourceId!: c,
      },
    ));
  }

  Future<void> _load() => _loader.load();

  String _key(String roomId, Json w) => '$roomId:${w['surface']}:${w['work']}';

  String _qty(Room r, String surface) {
    final a = r.measurement!.areas!;
    return switch (surface) {
          'floor' => a['floorM2'],
          'ceiling' => a['ceilingM2'],
          _ => a['wallNetM2'],
        }
        as String;
  }

  Future<void> _override(EstimateSelection s, Json work) async {
    final mats = [for (final m in work['materials'] as List) m as Json];
    if (mats.isEmpty) return;
    var mat = mats.first;
    final c = [TextEditingController(), TextEditingController(), TextEditingController(), TextEditingController()];
    void fill(Json m) {
      final p = (s.overrides[m['id']] ?? m['price']) as Json?;
      for (final (i, k) in const ['min', 'median', 'max'].indexed) {
        c[i].text = '${p?[k] ?? ''}';
      }
      c[3].text = (s.overrides[m['id']]?['reason'] as String?) ?? '';
    }

    fill(mat);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Ghi đè đơn giá vật liệu'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: UIConst.fieldGap,
            children: [
              DropdownButtonFormField<Json>(
                initialValue: mat,
                decoration: const InputDecoration(labelText: 'Vật liệu'),
                items: [for (final m in mats) DropdownMenuItem(value: m, child: Text('${m['id']} (${m['unit']})'))],
                onChanged: (m) => set(() {
                  mat = m ?? mat;
                  fill(mat);
                }),
              ),
              for (final (i, l) in const ['Thấp nhất', 'Trung bình', 'Cao nhất'].indexed)
                TextField(
                  controller: c[i],
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: '$l (đ/${mat['unit']})'),
                ),
              TextField(
                controller: c[3],
                decoration: const InputDecoration(labelText: 'Lý do (bắt buộc)'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                s.overrides.remove(mat['id']);
                Navigator.pop(ctx, true);
              },
              child: const Text('Bỏ ghi đè'),
            ),
            FilledButton(
              onPressed: () {
                final v = [for (final x in c.take(3)) int.tryParse(x.text.replaceAll(RegExp(r'[.\s,]'), ''))];
                if (v.contains(null) || c[3].text.trim().isEmpty) return;
                s.overrides[mat['id'] as String] = {
                  'min': v[0],
                  'median': v[1],
                  'max': v[2],
                  'reason': c[3].text.trim(),
                };
                s.materials.remove(mat['id']); // ghi đè giá thay cho sản phẩm đã chọn
                Navigator.pop(ctx, true);
              },
              child: const Text('Lưu'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) setState(() {});
  }

  /// C1: chọn sản phẩm cho 1 vật liệu của hạng mục → tính thử ngay (estimator) để thấy chi phí + chênh.
  Future<void> _chooseMaterial(String key, EstimateSelection s, String resourceId, Room room) async {
    final cat = _catByResource[resourceId];
    final m = await pickMaterial(
      context,
      resourceId: resourceId,
      title: '${room.name} · ${surfaceLabel[s.surface]} · ${cat?.name ?? resourceId}',
      current: s.materials[resourceId],
    );
    if (m == null || !mounted) return;
    setState(() {
      s.materials[resourceId] = m;
      s.overrides.remove(resourceId);
    });
    await _previewOf(key, s);
  }

  Future<void> _clearMaterial(String key, EstimateSelection s, String resourceId) async {
    setState(() => s.materials.remove(resourceId));
    await _previewOf(key, s);
  }

  Future<void> _previewOf(String key, EstimateSelection s) async {
    if (s.materials.isEmpty) {
      setState(() => _preview.remove(key));
      return;
    }
    final r = await getIt<BackgroundTasks>().run(
      'Tính lại hạng mục',
      (_) => _repo.preview(widget.projectId, [s]),
      silent: true,
    );
    if (!mounted) return;
    r.when(
      ok: (v) => setState(() => _preview[key] = (v['lines'] as List).first as Json),
      err: (e) {
        setState(() => _preview.remove(key));
        context.toast(e.message);
      },
    );
  }

  /// C5: mở chat AI gợi ý vật liệu; "Áp vào dự toán" → chọn sẵn hạng mục + vật liệu (thợ vẫn bấm Tính dự toán).
  Future<void> _openAssistant() async {
    final lines = await openAssistantChat(context, widget.projectId);
    if (lines == null || !mounted) return;
    await _applyAssistant(lines);
  }

  Future<void> _applyAssistant(List<ProposalLine> lines) async {
    final measured = {for (final r in _rooms) r.id};
    var applied = 0;
    final keys = <String>{};
    setState(() {
      for (final l in lines) {
        final m = l.material;
        if (m == null || !measured.contains(l.roomId)) continue;
        final k = '${l.roomId}:${l.surface}:${l.work}';
        final s = _sel[k] ??= EstimateSelection(roomId: l.roomId, surface: l.surface, work: l.work);
        s.materials[l.resourceId] = m;
        s.overrides.remove(l.resourceId);
        keys.add(k);
        applied++;
      }
    });
    context.toast(
      applied == lines.length
          ? 'Đã chọn $applied vật liệu vào dự toán, kiểm tra rồi bấm Tính dự toán'
          : 'Đã chọn $applied/${lines.length} vật liệu (khu vực chưa có số đo xác nhận bị bỏ qua)',
    );
    for (final k in keys) {
      await _previewOf(k, _sel[k]!);
    }
  }

  Future<void> _calc() async {
    setState(() => _busy = true);
    final m = [for (final c in _markup) num.tryParse(c.text.replaceAll(',', '.')) ?? 0];
    final name = _name.text.trim();
    final r = await _repo.create(
      widget.projectId,
      _sel.values.toList(),
      overheadPct: m[0],
      profitPct: m[1],
      vatPct: m[2],
      name: name.isEmpty ? null : name,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    r.when(
      ok: (e) => Navigator.of(context).pop(e),
      err: (e) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message))),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF8F8F8),
    appBar: AppPageHeader(
      title: 'Dự toán mới',
      actions: [
        AppButton(
          key: const Key('open-assistant'),
          title: 'Chat AI',
          width: 100,
          height: 35,
          buttonType: ButtonType.outline,
          prefixIcon: const Icon(Icons.auto_awesome, size: 18, color: ColorName.primary),
          onPressed: _openAssistant,
        ),
      ],
    ),
    body: AsyncView(
      loader: _loader,
      skeleton: const SkeletonList.cards(count: 2, lines: 5),
      builder: (_, _) => ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (_rooms.isEmpty)
            const ListTile(title: Text('Chưa có ${L.areaLower} nào có số đo đã xác nhận (tab ${L.area}).')),
          for (final r in _rooms)
            Card(
              color: Colors.white,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ListTile(title: Text(r.name), subtitle: Text(r.measurement!.dims)),
                  for (final w in _works) _workRow(r, w),
                ],
              ),
            ),
          if (_rooms.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                for (final (i, l) in const ['Chi phí chung %', 'Lợi nhuận %', 'VAT %'].indexed) ...[
                  if (i > 0) const SizedBox(width: UIConst.fieldGap),
                  Expanded(
                    child: TextField(
                      controller: _markup[i],
                      decoration: InputDecoration(labelText: l),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: UIConst.fieldGap),
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Tên phương án (tuỳ chọn, vd. Cơ bản, Cao cấp)'),
            ),
            const SizedBox(height: 12),
            AppButton(
              key: const Key('calc-estimate'),
              title: _busy ? 'Đang tính…' : 'Tính và lưu dự toán (${_sel.length} hạng mục)',
              isLoading: _busy,
              isButtonDisabled: _sel.isEmpty,
              onPressed: _sel.isEmpty || _busy ? null : _calc,
            ),
          ],
        ],
      ),
    ),
  );

  Widget _workRow(Room r, Json w) {
    final k = _key(r.id, w);
    final s = _sel[k];
    final resources = [
      for (final m in w['materials'] as List)
        if (_catByResource.containsKey((m as Json)['id'])) m['id'] as String,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _workCheck(r, w, k, s),
        if (s != null)
          for (final rid in resources) _materialRow(k, s, rid, r),
        if (s != null && _preview[k] != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(56, 0, 16, 8),
            child: Text(
              'Chi phí trực tiếp hạng mục (tính thử): ${vnd((_preview[k]!['directCost'] as Json)['median'] as num)}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
      ],
    );
  }

  /// Dòng "Gạch lát nền: [sản phẩm đã chọn | giá nhóm]" + nút chọn / bỏ chọn; chênh so với trung vị từ estimator.
  Widget _materialRow(String k, EstimateSelection s, String rid, Room r) {
    final cat = _catByResource[rid]!;
    final chosen = s.materials[rid];
    final g = cat.groupPrice;
    final res = (_preview[k]?['resources'] as List?)?.cast<Json>().where((x) => x['id'] == rid).firstOrNull;
    final diff = (res?['material'] as Json?)?['diffVsMedian'] as num?;
    final t = Theme.of(context).textTheme.bodySmall;
    return Padding(
      padding: const EdgeInsets.only(left: 40),
      child: ListTile(
        dense: true,
        leading: Icon(
          chosen == null ? Icons.inventory_2_outlined : Icons.check_circle,
          size: 20,
          color: chosen == null ? null : Colors.green,
        ),
        title: Text(
          '${cat.name}: ${chosen?.name ?? 'chưa chọn (dùng khoảng giá nhóm)'}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          chosen == null
              ? (g == null ? '' : 'Trung vị nhóm ${vnd(g.median)}/${cat.unit} (thấp ${vnd(g.min)} – cao ${vnd(g.max)})')
              : '${vnd(chosen.unitPrice)}/${chosen.unit} · ${chosen.sourceLabel}'
                    '${g == null ? '' : ' · trung vị nhóm ${vnd(g.median)}'}'
                    '${diff == null ? '' : ' · chênh ${diff >= 0 ? '+' : ''}${vnd(diff)}'}',
          style: t,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton(
              key: Key('choose-$k-$rid'),
              onPressed: () => _chooseMaterial(k, s, rid, r),
              child: Text(chosen == null ? 'Chọn vật liệu' : 'Đổi'),
            ),
            if (chosen != null)
              IconButton(
                tooltip: 'Bỏ chọn',
                icon: const Icon(Icons.close, size: 18),
                onPressed: () => _clearMaterial(k, s, rid),
              ),
          ],
        ),
      ),
    );
  }

  Widget _workCheck(Room r, Json w, String k, EstimateSelection? s) {
    return CheckboxListTile(
      dense: true,
      value: s != null,
      onChanged: (v) => setState(() {
        if (v == true) {
          _sel[k] = EstimateSelection(roomId: r.id, surface: w['surface'] as String, work: w['work'] as String);
        } else {
          _sel.remove(k);
          _preview.remove(k);
        }
      }),
      title: Text('${surfaceLabel[w['surface']]}: ${w['normName']}'),
      subtitle: Text(
        '${_qty(r, w['surface'] as String)} ${w['unit']}'
        '${s != null && s.overrides.isNotEmpty ? ' · ghi đè giá: ${s.overrides.keys.join(', ')}' : ''}',
      ),
      secondary: s == null
          ? null
          : IconButton(tooltip: 'Ghi đè giá', icon: const Icon(Icons.edit_note), onPressed: () => _override(s, w)),
    );
  }
}

typedef _EstData = ({List<Room> rooms, List<Json> works, Map<String, MaterialCategory> cats});
