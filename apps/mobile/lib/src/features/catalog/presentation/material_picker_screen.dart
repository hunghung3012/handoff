import 'dart:async';

import 'package:flutter/material.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/result/result.dart';
import '../data/catalog_repository.dart';
import '../domain/material.dart';
import '../../estimates/presentation/work_labels.dart' show unitLabel;
import '../../shops/presentation/shops_screen.dart';
import 'material_form_dialog.dart';

/// Mở theo [categoryId] của hao phí TT38. Giữ [resourceId] cho nơi còn dùng mã đại diện.
/// Trả vật liệu đã chọn (null nếu quay lại). [selectMode]=false: chỉ xem danh mục (vd. từ hồ sơ thợ).
Future<MaterialItem?> pickMaterial(BuildContext context, {String? resourceId, String? categoryId, String? region, String? title, MaterialItem? current}) =>
    Navigator.of(context).push<MaterialItem>(MaterialPageRoute(
      builder: (_) => MaterialPickerScreen(
        resourceId: categoryId == null && current == null ? resourceId : null,
        categoryId: categoryId ?? current?.categoryId,
        region: region,
        title: title,
        current: current,
      ),
    ));

class MaterialPickerScreen extends StatefulWidget {
  const MaterialPickerScreen({
    super.key,
    this.resourceId,
    this.categoryId,
    this.region,
    this.title,
    this.current,
    this.selectMode = true,
    this.repo,
    this.tasks,
    this.debounce = const Duration(milliseconds: 400),
  });

  final String? resourceId;
  final String? categoryId;

  /// C1 [3.3]: khu vực giá của dự án; bỏ trống → Đà Nẵng.
  final String? region;
  final String? title;
  final MaterialItem? current;
  final bool selectMode;

  /// Mặc định lấy từ DI; test truyền bản giả.
  final CatalogRepository? repo;
  final BackgroundTasks? tasks;
  final Duration debounce;

  @override
  State<MaterialPickerScreen> createState() => _MaterialPickerScreenState();
}

class _MaterialPickerScreenState extends State<MaterialPickerScreen> {
  late final CatalogRepository _repo = widget.repo ?? getIt<CatalogRepository>();
  late final BackgroundTasks _tasks = widget.tasks ?? getIt<BackgroundTasks>();
  final _q = TextEditingController();
  Timer? _debounce;

  List<MaterialCategory> _cats = [];
  late MaterialFilter _f = MaterialFilter(resourceId: widget.resourceId, category: widget.categoryId, region: widget.region);
  List<MaterialItem> _items = [];
  List<MaterialItem> _mine = [];
  int _total = 0;
  int _page = 1;
  bool _loading = false;

  /// Đã có kết quả tìm lần đầu: trước đó hiện khung chờ, không nói "không có sản phẩm".
  bool _loaded = false;
  String? _error;

  /// Nhóm đang áp dụng (chọn ở bộ lọc, hoặc nhóm duy nhất của tài nguyên).
  MaterialCategory? get _cat {
    final usable = _usableCats;
    if (_f.category != null) return usable.where((c) => c.id == _f.category).firstOrNull;
    return usable.length == 1 ? usable.first : null;
  }

  List<MaterialCategory> get _usableCats =>
      widget.categoryId != null ? _cats.where((c) => c.id == widget.categoryId).toList() :
      widget.resourceId == null ? _cats : _cats.where((c) => c.resourceId == widget.resourceId).toList();

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final r = await _tasks.run('Tải nhóm vật liệu', (_) => _repo.categories(region: widget.region), silent: true);
    if (!mounted) return;
    setState(() => r.when(ok: (v) => _cats = v, err: (e) => _error = e.message));
    await _search();
  }

  Future<void> _search({bool more = false}) async {
    final page = more ? _page + 1 : 1;
    setState(() => (_loading = true, _error = null));
    final f = _f;
    final r = await _tasks.run('Tìm vật liệu', (_) => _repo.search(f, page: page), silent: true);
    if (!mounted || f != _f) return;
    setState(() {
      _loading = false;
      r.when(
        ok: (p) {
          _loaded = true;
          _items = more ? [..._items, ...p.items] : p.items;
          _mine = p.mine;
          _total = p.total;
          _page = p.page;
        },
        err: (e) => _error = e.message,
      );
    });
  }

  void _apply(MaterialFilter f) {
    setState(() => _f = f);
    _search();
  }

  void _onQuery(String v) {
    _debounce?.cancel();
    _debounce = Timer(widget.debounce, () => _apply(_f.copyWith(q: () => v)));
  }

  Future<void> _priceRange() async {
    final lo = TextEditingController(text: _f.min?.toString() ?? '');
    final hi = TextEditingController(text: _f.max?.toString() ?? '');
    int? parse(String s) => int.tryParse(s.replaceAll(RegExp(r'[.\s,đ]'), ''));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Khoảng giá (đ/${unitLabel(_cat?.unit ?? 'đơn vị')})'),
        content: Column(mainAxisSize: MainAxisSize.min, spacing: UIConst.fieldGap, children: [
          TextField(key: const Key('price-min'), controller: lo, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Từ')),
          TextField(key: const Key('price-max'), controller: hi, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Đến')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Áp dụng')),
        ],
      ),
    );
    if (ok == true) _apply(_f.copyWith(min: () => parse(lo.text), max: () => parse(hi.text)));
  }

  Future<void> _open(MaterialItem m) async {
    final picked = await showModalBottomSheet<MaterialItem>(
      context: context,
      isScrollControlled: true,
      builder: (_) => MaterialDetailSheet(item: m, repo: _repo, selectMode: widget.selectMode, groupPrice: _groupOf(m)),
    );
    if (picked != null && mounted) Navigator.pop(context, picked);
  }

  Future<void> _addMaterial() async {
    final saved = await showDialog<MaterialItem>(
      context: context,
      builder: (_) => MaterialFormDialog(repo: _repo, categories: _usableCats, initialCategoryId: _cat?.id, returnItem: true),
    );
    if (saved != null && mounted) Navigator.pop(context, saved);
  }

  Future<void> _shops() async {
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const ShopsScreen()));
    if (mounted) await _search();
  }

  PriceRange? _groupOf(MaterialItem m) => _cats.where((c) => c.id == m.categoryId).firstOrNull?.groupPrice;

  @override
  Widget build(BuildContext context) {
    final cat = _cat;
    final brands = cat?.brands ?? const <String>[];
    final sizes = cat?.sizes ?? const <String>[];
    final filtered = _f.category != widget.categoryId || _f.brand != null || _f.size != null || _f.min != null || _f.max != null;
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Chọn vật liệu'),
          if (widget.title != null)
            Text(widget.title!, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
        ]),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: TextField(
            key: const Key('material-search'),
            controller: _q,
            onChanged: _onQuery,
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Tìm tên, hãng, kích thước (gõ không dấu được)'),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(children: [
            // Đặt đầu hàng để luôn thấy (hàng lọc cuộn ngang).
            if (filtered)
              TextButton.icon(
                key: const Key('filter-clear'),
                onPressed: () => _apply(MaterialFilter(q: _f.q, resourceId: widget.resourceId, category: widget.categoryId, region: widget.region)),
                icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                label: const Text('Xoá lọc'),
              ),
            if (_usableCats.length > 1)
              _Drop(
                key: const Key('filter-category'),
                label: 'Nhóm',
                value: _f.category,
                options: {for (final c in _usableCats) c.id: c.name},
                onChanged: (v) => _apply(_f.copyWith(category: () => v, brand: () => null, size: () => null)),
              ),
            if (brands.isNotEmpty)
              _Drop(key: const Key('filter-brand'), label: 'Hãng', value: _f.brand, options: {for (final b in brands) b: b},
                  onChanged: (v) => _apply(_f.copyWith(brand: () => v))),
            if (sizes.isNotEmpty)
              _Drop(key: const Key('filter-size'), label: 'Kích thước', value: _f.size, options: {for (final s in sizes) s: s},
                  onChanged: (v) => _apply(_f.copyWith(size: () => v))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: ActionChip(
                key: const Key('filter-price'),
                avatar: const Icon(Icons.payments_outlined, size: 18),
                label: Text(_f.min == null && _f.max == null ? 'Khoảng giá' : '${vnd(_f.min)} – ${vnd(_f.max)}'),
                onPressed: _priceRange,
              ),
            ),
          ]),
        ),
        if (cat?.groupPrice case final g?)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              'Giá nhóm "${cat!.name}" (đ/${unitLabel(cat.unit)}): thấp ${vnd(g.min)} · trung vị ${vnd(g.median)} · cao ${vnd(g.max)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (_error != null && _loaded) ListTile(leading: const Icon(Icons.error_outline), title: Text(_error!)),
        Expanded(
          child: !_loaded
              ? (_error != null ? ErrorState(message: _error!, onRetry: _init) : const SkeletonList.tiles())
              : ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            if (_mine.isNotEmpty) ...[
              const _Section('Vật liệu của tôi (giá thợ nhập)'),
              for (final m in _mine) MaterialCard(item: m, current: widget.current, selectMode: widget.selectMode, onTap: () => _open(m)),
            ],
            _Section('Công bố giá Sở XD ${priceRegions[widget.region ?? 'da-nang'] ?? ''} ($_total sản phẩm)'),
            if (!_loading && _items.isEmpty) const ListTile(title: Text('Không có sản phẩm khớp bộ lọc.')),
            for (final m in _items) MaterialCard(item: m, current: widget.current, selectMode: widget.selectMode, onTap: () => _open(m)),
            if (_items.length < _total)
              Center(
                child: TextButton(
                  key: const Key('load-more'),
                  onPressed: _loading ? null : () => _search(more: true),
                  child: Text(_loading ? 'Đang tải…' : 'Tải thêm (${_total - _items.length})'),
                ),
              ),
            if (widget.selectMode) ...[
              const Divider(),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Wrap(spacing: 8, children: [
                OutlinedButton.icon(key: const Key('picker-add-material'), onPressed: _cats.isEmpty ? null : _addMaterial,
                  icon: const Icon(Icons.add), label: const Text('Thêm vật liệu mới')),
                OutlinedButton.icon(key: const Key('picker-shops'), onPressed: _shops,
                  icon: const Icon(Icons.storefront_outlined), label: const Text('Tìm cửa hàng gần')),
              ])),
            ],
          ]),
        ),
      ]),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall),
      );
}

class _Drop extends StatelessWidget {
  const _Drop({super.key, required this.label, required this.value, required this.options, required this.onChanged});
  final String label;
  final String? value;
  final Map<String, String> options;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: DropdownButton<String?>(
          value: value,
          hint: Text(label),
          underline: const SizedBox.shrink(),
          items: [
            DropdownMenuItem<String?>(value: null, child: Text('$label: tất cả')),
            for (final e in options.entries) DropdownMenuItem<String?>(value: e.key, child: Text(e.value)),
          ],
          onChanged: onChanged,
        ),
      );
}

/// Thẻ 1 vật liệu: tên, quy cách, giá/đơn vị, nhãn nguồn, cảnh báo chưa kiểm chứng.
class MaterialCard extends StatelessWidget {
  const MaterialCard({super.key, required this.item, required this.onTap, this.current, this.selectMode = true});
  final MaterialItem item;
  final MaterialItem? current;
  final bool selectMode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final chosen = current == item;
    final blocked = selectMode && !item.selectable;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      color: chosen ? scheme.primaryContainer : null,
      child: ListTile(
        onTap: onTap,
        leading: item.photoUrl != null
            ? ClipRRect(borderRadius: BorderRadius.circular(6), child: Image.network(item.photoUrl!, width: 44, height: 44, fit: BoxFit.cover))
            : Icon(item.custom ? Icons.storefront_outlined : Icons.inventory_2_outlined),
        title: Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Wrap(spacing: 6, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (item.subtitle.isNotEmpty) Text(item.subtitle),
          _Tag(item.custom ? 'Giá thợ nhập' : 'Sở XD ${priceRegions[item.region] ?? ''}'.trim(), color: item.custom ? scheme.tertiaryContainer : scheme.secondaryContainer),
          if (item.custom && isStalePrice(item))
            _Tag('Giá cũ > 90 ngày', color: Colors.amber.shade100, icon: Icons.warning_amber_rounded),
          if (!item.verified && !item.custom)
            Tooltip(
              message: item.issues.join('\n'),
              child: const _Tag('Chưa kiểm chứng', color: Color(0xFFFFE0B2), icon: Icons.warning_amber_rounded),
            ),
          if (blocked) const _Tag('Không chọn được', color: Color(0xFFE0E0E0)),
        ]),
        trailing: Text(
          item.unitPrice == null ? 'Chưa quy đổi\nđ/${unitLabel(item.unit)}' : '${vnd(item.unitPrice)}\n/${unitLabel(item.unit)}',
          textAlign: TextAlign.right,
          style: TextStyle(fontWeight: FontWeight.w600, color: blocked ? scheme.outline : null),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {required this.color, this.icon});
  final String text;
  final Color color;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) Icon(icon, size: 14),
          Flexible(child: Text(text, style: const TextStyle(fontSize: 11))),
        ]),
      );
}

/// Chi tiết vật liệu: nguồn giá (văn bản, trang), cách quy đổi đơn vị, cờ kiểm chứng, khoảng giá nhóm; nút Chọn.
class MaterialDetailSheet extends StatefulWidget {
  const MaterialDetailSheet({super.key, required this.item, required this.repo, this.selectMode = true, this.groupPrice});
  final MaterialItem item;
  final CatalogRepository repo;
  final bool selectMode;
  final PriceRange? groupPrice;

  @override
  State<MaterialDetailSheet> createState() => _MaterialDetailSheetState();
}

class _MaterialDetailSheetState extends State<MaterialDetailSheet> {
  Json? _doc;

  @override
  void initState() {
    super.initState();
    if (!widget.item.custom) {
      widget.repo.detail(widget.item.id).then((r) {
        if (!mounted) return;
        if (r case Ok(:final value)) setState(() => _doc = value['document'] as Json?);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.item;
    final g = widget.groupPrice;
    final t = Theme.of(context).textTheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(m.name, style: t.titleMedium),
          if (m.subtitle.isNotEmpty) Text(m.subtitle),
          if (m.spec != null && m.sizeLabel != null) Text('Quy cách: ${m.spec}', style: t.bodySmall),
          const SizedBox(height: 8),
          Text(m.unitPrice == null ? 'Chưa quy đổi được giá sang đ/${unitLabel(m.unit)}' : '${vnd(m.unitPrice)} / ${unitLabel(m.unit)} (chưa VAT)', style: t.titleLarge),
          if (g != null) Text('Giá nhóm: thấp ${vnd(g.min)} · trung vị ${vnd(g.median)} · cao ${vnd(g.max)}', style: t.bodySmall),
          const Divider(),
          _row(Icons.source_outlined, 'Nguồn giá', m.sourceLabel + (m.note != null ? ' — ${m.note}' : '')),
          if (_doc != null) _row(Icons.description_outlined, 'Văn bản', '${_doc!['title']}${_doc!['issuedOn'] != null ? ' (${(_doc!['issuedOn'] as String).substring(0, 10)})' : ''}'),
          if (m.conversion != null) _row(Icons.calculate_outlined, 'Quy đổi', m.conversion!),
          for (final i in m.issues) _row(Icons.warning_amber_rounded, 'Cần kiểm', i, color: Colors.orange.shade800),
          const SizedBox(height: 12),
          if (widget.selectMode)
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const Key('material-choose'),
                onPressed: m.selectable ? () => Navigator.pop(context, m) : null,
                icon: const Icon(Icons.check),
                label: Text(m.selectable ? 'Chọn vật liệu này' : 'Không chọn được (chưa quy đổi giá / nhóm chỉ để xem)'),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _row(IconData icon, String label, String text, {Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text.rich(TextSpan(children: [
            TextSpan(text: '$label: ', style: const TextStyle(fontWeight: FontWeight.w600)),
            TextSpan(text: text, style: TextStyle(color: color)),
          ]))),
        ]),
      );
}
