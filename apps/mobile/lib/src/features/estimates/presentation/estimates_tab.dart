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
import '../../assistant/presentation/assistant_chat_screen.dart';
import 'compare_screen.dart';

const surfaceLabel = {'floor': 'Sàn', 'wall': 'Tường', 'ceiling': 'Trần'};

/// C2 + D2 (thợ): chọn công việc cho từng bề mặt của phòng đã đo → estimator tính → lưu dự toán.
class EstimatesTab extends StatefulWidget {
  const EstimatesTab({super.key, required this.projectId, this.canEdit = true, this.onCreateQuote});
  final String projectId;

  /// Chỉ tính dự toán mới / lập báo giá trước khi ký.
  final bool canEdit;

  /// Bước báo giá: tạo báo giá nháp từ dự toán đã chọn.
  final Future<void> Function(Json estimate)? onCreateQuote;

  @override
  State<EstimatesTab> createState() => _EstimatesTabState();
}

class _EstimatesTabState extends State<EstimatesTab> {
  final _repo = getIt<EstimatesRepository>();
  /// Khu vực đã đo + công việc + dự toán đã lưu + nhóm vật liệu: 4 request chạy song song, có cache.
  late final _loader = AsyncLoader<_EstData>(
    _fetch,
    cacheKey: 'estimates:${widget.projectId}',
    cache: getIt<SwrCache>(),
    tasks: getIt<BackgroundTasks>(),
    label: 'Tải dự toán',
  );
  List<Room> get _rooms => _loader.data?.rooms ?? const [];
  List<Json> get _works => _loader.data?.works ?? const [];
  List<Json> get _estimates => _loader.data?.estimates ?? const [];
  final Map<String, EstimateSelection> _sel = {};

  /// C1: nhóm vật liệu theo tài nguyên định mức (tên nhóm + khoảng giá để so sánh).
  Map<String, MaterialCategory> get _catByResource => _loader.data?.cats ?? const {};

  /// Kết quả tính thử của từng hạng mục (estimator): chi phí + chênh so với trung vị khi đã chọn vật liệu.
  final Map<String, Json> _preview = {};
  final _markup = [TextEditingController(text: '10'), TextEditingController(text: '8'), TextEditingController(text: '10')];
  bool _busy = false;

  /// C4: tên phương án khi lưu + các dự toán chọn để so sánh.
  final _name = TextEditingController();
  final Set<String> _cmp = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _loader.dispose();
    super.dispose();
  }

  Future<Result<_EstData>> _fetch() async {
    final (rooms, cat, ests, cats) = await (
      getIt<RoomsRepository>().list(widget.projectId),
      _repo.catalog(widget.projectId),
      _repo.list(widget.projectId),
      getIt<CatalogRepository>().categories(),
    ).wait;
    final err = [rooms, cat, ests].whereType<Err<Object?>>().firstOrNull;
    if (err != null) return Err(err.error);
    return Ok((
      rooms: [for (final r in (rooms as Ok<List<Room>>).value) if (r.measurement?.areas != null) r],
      works: [for (final w in (cat as Ok<Json>).value['items'] as List) w as Json],
      estimates: (ests as Ok<List<Json>>).value,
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
    return switch (surface) { 'floor' => a['floorM2'], 'ceiling' => a['ceilingM2'], _ => a['wallNetM2'] } as String;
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
          content: Column(mainAxisSize: MainAxisSize.min, children: [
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
              TextField(controller: c[i], keyboardType: TextInputType.number, decoration: InputDecoration(labelText: '$l (đ/${mat['unit']})')),
            TextField(controller: c[3], decoration: const InputDecoration(labelText: 'Lý do (bắt buộc)')),
          ]),
          actions: [
            TextButton(
                onPressed: () {
                  s.overrides.remove(mat['id']);
                  Navigator.pop(ctx, true);
                },
                child: const Text('Bỏ ghi đè')),
            FilledButton(
              onPressed: () {
                final v = [for (final x in c.take(3)) int.tryParse(x.text.replaceAll(RegExp(r'[.\s,]'), ''))];
                if (v.contains(null) || c[3].text.trim().isEmpty) return;
                s.overrides[mat['id'] as String] = {'min': v[0], 'median': v[1], 'max': v[2], 'reason': c[3].text.trim()};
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
    final r = await getIt<BackgroundTasks>().run('Tính lại hạng mục', (_) => _repo.preview(widget.projectId, [s]), silent: true);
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
    final lines = await Navigator.of(context).push<List<ProposalLine>>(
      MaterialPageRoute(builder: (_) => AssistantChatScreen(projectId: widget.projectId)),
    );
    if (lines == null || !mounted) return;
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
    context.toast(applied == lines.length
        ? 'Đã chọn $applied vật liệu vào dự toán, kiểm tra rồi bấm Tính dự toán'
        : 'Đã chọn $applied/${lines.length} vật liệu (khu vực chưa có số đo xác nhận bị bỏ qua)');
    for (final k in keys) {
      await _previewOf(k, _sel[k]!);
    }
  }

  Future<void> _calc() async {
    setState(() => _busy = true);
    final m = [for (final c in _markup) num.tryParse(c.text.replaceAll(',', '.')) ?? 0];
    final name = _name.text.trim();
    final r = await _repo.create(widget.projectId, _sel.values.toList(),
        overheadPct: m[0], profitPct: m[1], vatPct: m[2], name: name.isEmpty ? null : name);
    if (!mounted) return;
    setState(() => _busy = false);
    r.when(
      ok: (e) {
        _sel.clear();
        _preview.clear();
        _name.clear();
        _showEstimate(e);
        _load();
      },
      err: (e) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message))),
    );
  }

  /// C4: mở màn so sánh các phương án đã đánh dấu (theo thứ tự trong danh sách).
  void _compare() {
    final ids = [for (final e in _estimates) if (_cmp.contains(e['id'])) e['id'] as String];
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CompareScreen(projectId: widget.projectId, estimateIds: ids)));
  }

  Future<void> _rename(Json e) async {
    final c = TextEditingController(text: e['name'] as String? ?? '');
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tên phương án'),
        content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(hintText: 'vd. Cơ bản, Khá, Cao cấp')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Lưu')),
        ],
      ),
    );
    c.dispose();
    if (v == null || v.isEmpty || !mounted) return;
    final r = await _repo.rename(e['id'] as String, v);
    if (!mounted) return;
    r.when(ok: (_) => _load(), err: (err) => context.toast(err.message));
  }

  void _showEstimate(Json e) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => EstimateView(estimate: e, onCreateQuote: widget.canEdit ? widget.onCreateQuote : null),
      );

  @override
  Widget build(BuildContext context) => AsyncView(
        loader: _loader,
        skeleton: const SkeletonList.cards(count: 2, lines: 5),
        builder: (_, _) => ListView(padding: const EdgeInsets.all(12), children: [
          if (widget.canEdit && _rooms.isNotEmpty)
            Card(
              color: Theme.of(context).colorScheme.primaryContainer,
              child: ListTile(
                key: const Key('open-assistant'),
                leading: const Icon(Icons.auto_awesome),
                title: const Text('Chat AI gợi ý vật liệu'),
                subtitle: const Text('AI hỏi nhu cầu, gợi ý sản phẩm trong catalog; anh/chị sửa rồi áp vào dự toán'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _openAssistant,
              ),
            ),
          if (_rooms.isEmpty) const ListTile(title: Text('Chưa có ${L.areaLower} nào có số đo đã xác nhận (tab ${L.area}).')),
          for (final r in _rooms)
            Card(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                ListTile(title: Text(r.name), subtitle: Text(r.measurement!.dims)),
                for (final w in _works)
                  if (widget.canEdit) _workRow(r, w),
              ]),
            ),
          if (_rooms.isNotEmpty && widget.canEdit) ...[
            const SizedBox(height: 8),
            Row(children: [
              for (final (i, l) in const ['Chi phí chung %', 'Lợi nhuận %', 'VAT %'].indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: TextField(controller: _markup[i], decoration: InputDecoration(labelText: l))),
              ],
            ]),
            TextField(controller: _name, decoration: const InputDecoration(labelText: 'Tên phương án (tuỳ chọn, vd. Cơ bản, Cao cấp)')),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _sel.isEmpty || _busy ? null : _calc,
              icon: const Icon(Icons.calculate_outlined),
              label: Text(_busy ? 'Đang tính…' : 'Tính dự toán (${_sel.length} hạng mục)'),
            ),
          ],
          const Divider(height: 32),
          Row(children: [
            Expanded(child: Text('Dự toán đã lưu (phương án)', style: Theme.of(context).textTheme.titleMedium)),
            if (_estimates.length >= 2)
              FilledButton.tonalIcon(
                key: const Key('compare-open'),
                onPressed: _cmp.length < 2 ? null : _compare,
                icon: const Icon(Icons.compare_outlined),
                label: Text('So sánh (${_cmp.length})'),
              ),
          ]),
          if (_estimates.length >= 2) Text('Đánh dấu 2–4 phương án để so.', style: Theme.of(context).textTheme.bodySmall),
          if (_estimates.isEmpty) const ListTile(title: Text('Chưa có.')),
          for (final e in _estimates)
            ListTile(
              leading: _estimates.length >= 2
                  ? Checkbox(
                      key: Key('cmp-${e['id']}'),
                      value: _cmp.contains(e['id']),
                      onChanged: (on) => setState(() {
                        if (on == true && _cmp.length < 4) {
                          _cmp.add(e['id'] as String);
                        } else {
                          _cmp.remove(e['id']);
                        }
                      }),
                    )
                  : const Icon(Icons.request_quote_outlined),
              title: Text('${e['name'] ?? 'Chưa đặt tên'} · ${vnd((e['result']['totals']['total'] as Json)['median'] as num)}'),
              subtitle: Text('${(e['items'] as List).length} hạng mục · ${(e['createdAt'] as String).substring(0, 16).replaceFirst('T', ' ')}'),
              trailing: IconButton(tooltip: 'Đặt tên phương án', icon: const Icon(Icons.edit_outlined, size: 18), onPressed: () => _rename(e)),
              onTap: () => _showEstimate(e),
            ),
        ]),
      );

  Widget _workRow(Room r, Json w) {
    final k = _key(r.id, w);
    final s = _sel[k];
    final resources = [
      for (final m in w['materials'] as List)
        if (_catByResource.containsKey((m as Json)['id'])) m['id'] as String,
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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
    ]);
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
        leading: Icon(chosen == null ? Icons.inventory_2_outlined : Icons.check_circle, size: 20, color: chosen == null ? null : Colors.green),
        title: Text('${cat.name}: ${chosen?.name ?? 'chưa chọn (dùng khoảng giá nhóm)'}', maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          chosen == null
              ? (g == null ? '' : 'Trung vị nhóm ${vnd(g.median)}/${cat.unit} (thấp ${vnd(g.min)} – cao ${vnd(g.max)})')
              : '${vnd(chosen.unitPrice)}/${chosen.unit} · ${chosen.sourceLabel}'
                  '${g == null ? '' : ' · trung vị nhóm ${vnd(g.median)}'}'
                  '${diff == null ? '' : ' · chênh ${diff >= 0 ? '+' : ''}${vnd(diff)}'}',
          style: t,
        ),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          TextButton(
            key: Key('choose-$k-$rid'),
            onPressed: () => _chooseMaterial(k, s, rid, r),
            child: Text(chosen == null ? 'Chọn vật liệu' : 'Đổi'),
          ),
          if (chosen != null)
            IconButton(tooltip: 'Bỏ chọn', icon: const Icon(Icons.close, size: 18), onPressed: () => _clearMaterial(k, s, rid)),
        ]),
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
      subtitle: Text('${_qty(r, w['surface'] as String)} ${w['unit']}'
          '${s != null && s.overrides.isNotEmpty ? ' · ghi đè giá: ${s.overrides.keys.join(', ')}' : ''}'),
      secondary: s == null
          ? null
          : IconButton(tooltip: 'Ghi đè giá', icon: const Icon(Icons.edit_note), onPressed: () => _override(s, w)),
    );
  }
}

/// Chi tiết 1 dự toán: từng dòng + tổng (min/median/max) + cảnh báo giá.
class EstimateView extends StatelessWidget {
  const EstimateView({super.key, required this.estimate, this.onCreateQuote});
  final Json estimate;
  final Future<void> Function(Json estimate)? onCreateQuote;

  @override
  Widget build(BuildContext context) {
    final res = estimate['result'] as Json;
    final t = res['totals'] as Json;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      builder: (_, ctl) => ListView(controller: ctl, padding: const EdgeInsets.all(16), children: [
        Text('Dự toán ${res['region']} ${res['period']}', style: Theme.of(context).textTheme.titleLarge),
        for (final w in res['warnings'] as List)
          Text('⚠ $w', style: const TextStyle(color: Colors.orange)),
        const Divider(),
        for (final l in res['lines'] as List)
          ListTile(
            dense: true,
            title: Text('${l['room']} · ${surfaceLabel[l['surface']]} · ${l['label'] ?? l['normName']}'),
            subtitle: Text([
              '${l['quantity']} ${l['unit']} · ${l['normCode']}',
              // C1: vật liệu đã chọn + nguồn giá + chênh so với trung vị nhóm (estimator tính).
              for (final r in (l['resources'] as List? ?? const []).cast<Json>())
                if (r['material'] case final Json m)
                  '↳ ${m['name']} — ${vnd(m['unitPrice'] as num?)}/${r['unit']} · ${m['source']}'
                  '${m['diffVsMedian'] == null ? '' : ' · chênh ${(m['diffVsMedian'] as num) >= 0 ? '+' : ''}${vnd(m['diffVsMedian'] as num)}'}',
              // D3: gạch sàn theo sơ đồ cắt (thay hệ số định mức).
              for (final r in (l['resources'] as List? ?? const []).cast<Json>())
                if (r['cutting'] case final Json c) '   ${c['note']} (định mức ${c['normQuantity']} m²)',
            ].join('\n')),
            trailing: Text(vnd((l['directCost'] as Json)['median'] as num)),
          ),
        const Divider(),
        for (final (k, label) in const [
          ('direct', 'Trực tiếp'),
          ('overhead', 'Chi phí chung'),
          ('profit', 'Lợi nhuận'),
          ('vat', 'VAT'),
          ('total', 'TỔNG'),
        ])
          ListTile(dense: true, title: Text(label), trailing: Text(vndRange(t[k] as Json))),
        if (onCreateQuote != null) ...[
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: () async {
              Navigator.pop(context);
              await onCreateQuote!(estimate);
            },
            icon: const Icon(Icons.description_outlined),
            label: const Text('Lập báo giá từ dự toán này'),
          ),
        ],
      ]),
    );
  }
}

typedef _EstData = ({List<Room> rooms, List<Json> works, List<Json> estimates, Map<String, MaterialCategory> cats});
