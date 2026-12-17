import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/result/result.dart';
import '../data/catalog_repository.dart';
import '../domain/material.dart';
import '../domain/material_import.dart';
import 'import/import_choice_sheet.dart';
import 'material_picker_screen.dart';
import 'my_materials_screen.dart';

/// Số 12–13 (trang thử, route /dev/materials): quản lý vật liệu.
/// Tab "Sở Xây dựng": công bố giá, chỉ xem. Tab "Của tôi": vật liệu của thợ, thêm / sửa / xoá / ảnh + nút Import.
/// Gọi API thật của app; sau này tích hợp chỉ cần gắn màn này vào menu.
class MaterialsManagerScreen extends StatelessWidget {
  const MaterialsManagerScreen({super.key, this.repo, this.initialTab = 0});
  final CatalogRepository? repo;
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    final r = repo ?? getIt<CatalogRepository>();
    return DefaultTabController(
      length: 2,
      initialIndex: initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Quản lý vật liệu'),
          bottom: const TabBar(tabs: [
            Tab(icon: Icon(Icons.account_balance_outlined), text: 'Sở Xây dựng'),
            Tab(icon: Icon(Icons.inventory_2_outlined), text: 'Của tôi'),
          ]),
        ),
        body: TabBarView(children: [_PublishedTab(repo: r), _MineTab(repo: r)]),
      ),
    );
  }
}

// ----------------------------------------------------------------------------- tab Sở Xây dựng
class _PublishedTab extends StatefulWidget {
  const _PublishedTab({required this.repo});
  final CatalogRepository repo;

  @override
  State<_PublishedTab> createState() => _PublishedTabState();
}

class _PublishedTabState extends State<_PublishedTab> with AutomaticKeepAliveClientMixin {
  final _q = TextEditingController();
  Timer? _debounce;
  List<MaterialCategory> _cats = const [];
  String? _cat;
  final List<MaterialItem> _items = [];
  int _total = 0;
  int _page = 1;
  bool _loading = false;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    widget.repo.categories().then((r) {
      if (!mounted) return;
      if (r case Ok(:final value)) setState(() => _cats = value);
    });
    _reload();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    _items.clear();
    _page = 1;
    await _more();
  }

  Future<void> _more() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final r = await widget.repo.search(MaterialFilter(q: _q.text, category: _cat), page: _page);
    if (!mounted) return;
    setState(() {
      _loading = false;
      switch (r) {
        case Ok(:final value):
          _items.addAll(value.items);
          _total = value.total;
          _page++;
        case Err(:final error):
          _error = error.message;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final scheme = Theme.of(context).colorScheme;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: TextField(
          key: const Key('pub-search'),
          controller: _q,
          decoration: InputDecoration(
            hintText: 'Tìm theo tên, hãng, kích thước…',
            prefixIcon: const Icon(Icons.search),
            filled: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            isDense: true,
          ),
          onChanged: (_) {
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 350), _reload);
          },
        ),
      ),
      SizedBox(
        height: 44,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ChoiceChip(
              label: const Text('Tất cả'),
              selected: _cat == null,
              onSelected: (_) {
                setState(() => _cat = null);
                _reload();
              },
            ),
          ),
          for (final c in _cats)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(c.name),
                selected: _cat == c.id,
                onSelected: (_) {
                  setState(() => _cat = c.id);
                  _reload();
                },
              ),
            ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Row(children: [
          Icon(Icons.info_outline, size: 16, color: scheme.outline),
          const SizedBox(width: 6),
          Expanded(
            child: Text('Công bố giá vật liệu của Sở Xây dựng Hà Nội, chỉ xem. $_total sản phẩm.',
                style: TextStyle(fontSize: 12.5, color: scheme.outline)),
          ),
        ]),
      ),
      Expanded(
        child: _error != null && _items.isEmpty
            ? ErrorState(message: _error!, onRetry: _reload)
            : ListView.builder(
                padding: const EdgeInsets.only(bottom: 24),
                itemCount: _items.length + 1,
                itemBuilder: (_, i) {
                  if (i < _items.length) {
                    final m = _items[i];
                    return MaterialCard(
                      item: m,
                      selectMode: false,
                      onTap: () => showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        builder: (_) => MaterialDetailSheet(item: m, repo: widget.repo, selectMode: false),
                      ),
                    );
                  }
                  if (_loading) return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
                  if (_items.isEmpty) return const EmptyState(icon: Icons.search_off, message: 'Không có sản phẩm nào khớp.');
                  if (_items.length < _total) {
                    return Center(child: TextButton(onPressed: _more, child: Text('Xem thêm (${_total - _items.length})')));
                  }
                  return const SizedBox.shrink();
                },
              ),
      ),
    ]);
  }
}

// ----------------------------------------------------------------------------- tab Của tôi
class _MineTab extends StatefulWidget {
  const _MineTab({required this.repo});
  final CatalogRepository repo;

  @override
  State<_MineTab> createState() => _MineTabState();
}

class _MineTabState extends State<_MineTab> with AutomaticKeepAliveClientMixin {
  final _tasks = getIt<BackgroundTasks>();
  List<MaterialCategory> _cats = const [];
  List<MaterialItem> _items = const [];
  bool _loading = true;
  String? _error;
  final _q = TextEditingController();

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final (cats, mine) = await (widget.repo.categories(), widget.repo.mine()).wait;
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = null;
      if (cats case Ok(:final value)) _cats = value;
      switch (mine) {
        case Ok(:final value):
          _items = value;
        case Err(:final error):
          _error = error.message;
      }
    });
  }

  Future<void> _edit([MaterialItem? m]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => MaterialFormDialog(repo: widget.repo, categories: _cats, item: m),
    );
    if (saved == true) await _load();
  }

  Future<void> _delete(MaterialItem m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xoá vật liệu?'),
        content: Text('"${m.name}" sẽ không còn chọn được khi lập dự toán mới. Dự toán / báo giá cũ vẫn giữ nguyên.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Xoá')),
        ],
      ),
    );
    if (ok != true) return;
    await _tasks.run('Xoá vật liệu', (_) => widget.repo.deleteMine(m.id), success: (_) => 'Đã xoá "${m.name}"');
    await _load();
  }

  Future<void> _photo(MaterialItem m) async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1200);
    if (f == null) return;
    final bytes = await f.readAsBytes();
    await _tasks.run('Tải ảnh vật liệu', (p) => widget.repo.uploadPhoto(m.id, bytes, f.name, onProgress: p), success: (_) => 'Đã tải ảnh lên');
    await _load();
  }

  Future<void> _import() async {
    final changed = await showImportChoiceSheet(context, repo: widget.repo, categories: _cats);
    if (changed == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final words = _q.text.trim().toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final shown = [
      for (final m in _items)
        if (words.every((w) => [m.name, m.brand, m.spec, m.code, m.supplier, m.category].whereType<String>().join(' ').toLowerCase().contains(w))) m,
    ];
    return Scaffold(
      floatingActionButton: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
        FloatingActionButton.extended(
          heroTag: 'fab-import',
          key: const Key('mine-import'),
          onPressed: _cats.isEmpty ? null : _import,
          icon: const Icon(Icons.upload_file),
          label: const Text('Import'),
        ),
        const SizedBox(height: 10),
        FloatingActionButton.extended(
          heroTag: 'fab-add',
          onPressed: _cats.isEmpty ? null : _edit,
          icon: const Icon(Icons.add),
          label: const Text('Thêm vật liệu'),
        ),
      ]),
      body: _loading && _items.isEmpty
          ? const SkeletonList.tiles(count: 5)
          : _error != null
              ? ErrorState(message: _error!, onRetry: _load)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.only(bottom: 160), children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                      child: TextField(
                        controller: _q,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: 'Tìm trong ${_items.length} vật liệu của tôi…',
                          prefixIcon: const Icon(Icons.search),
                          filled: true,
                          isDense: true,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                        ),
                      ),
                    ),
                    if (_items.isEmpty)
                      EmptyState(
                        icon: Icons.inventory_2_outlined,
                        message: 'Chưa có vật liệu nào. Thêm tay hoặc Import từ file Excel / PDF báo giá.',
                        actionLabel: _cats.isEmpty ? null : 'Import từ file',
                        onAction: _cats.isEmpty ? null : _import,
                      ),
                    for (final m in shown)
                      _MyMaterialTile(item: m, onEdit: () => _edit(m), onPhoto: () => _photo(m), onDelete: () => _delete(m)),
                  ]),
                ),
    );
  }
}

class _MyMaterialTile extends StatelessWidget {
  const _MyMaterialTile({required this.item, required this.onEdit, required this.onPhoto, required this.onDelete});
  final MaterialItem item;
  final VoidCallback onEdit;
  final VoidCallback onPhoto;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final m = item;
    final facts = <(IconData, String)>[
      if (m.code != null) (Icons.qr_code_2, m.code!),
      if (m.brand != null) (Icons.sell_outlined, m.brand!),
      if (m.spec != null) (Icons.straighten, m.spec!),
      if (m.color != null) (Icons.palette_outlined, m.color!),
      if (m.origin != null) (Icons.public, m.origin!),
      if (m.supplier != null) (Icons.storefront_outlined, m.supplier!),
      if (m.quotedAt != null) (Icons.event_outlined, 'Báo giá ${_vnDate(m.quotedAt!)}'),
    ];
    final ps = m.priceSource ?? 'manual';
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 72,
                height: 72,
                child: m.photoUrl != null
                    ? Image.network(m.photoUrl!, fit: BoxFit.cover)
                    : ColoredBox(color: scheme.surfaceContainerHighest, child: Icon(Icons.image_outlined, color: scheme.outline)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(m.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                const SizedBox(height: 2),
                Text(m.category ?? m.categoryId, style: TextStyle(fontSize: 12.5, color: scheme.outline)),
                const SizedBox(height: 6),
                Wrap(spacing: 10, runSpacing: 4, children: [
                  for (final (icon, text) in facts)
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(icon, size: 14, color: scheme.outline),
                      const SizedBox(width: 3),
                      Text(text, style: const TextStyle(fontSize: 12.5)),
                    ]),
                ]),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 4, children: [
                  _Pill(priceSourceLabel[ps] ?? ps, color: ps == 'catalog' ? const Color(0xFFFFF1D6) : scheme.secondaryContainer),
                  if (m.importedVia == 'ai') const _Pill('Nhập qua AI', color: Color(0xFFEDE7FE), icon: Icons.auto_awesome),
                  if (m.importedVia == 'template') const _Pill('Nhập từ file mẫu', color: Color(0xFFE3F2FD), icon: Icons.table_view),
                ]),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(vnd(m.unitPrice), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: scheme.primary)),
              Text('/${m.unit}', style: TextStyle(fontSize: 12, color: scheme.outline)),
              PopupMenuButton<String>(
                key: Key('mine-menu-${m.id}'),
                onSelected: (v) => switch (v) { 'photo' => onPhoto(), 'delete' => onDelete(), _ => onEdit() },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('Sửa'))),
                  PopupMenuItem(value: 'photo', child: ListTile(leading: Icon(Icons.photo_camera_outlined), title: Text('Đổi ảnh'))),
                  PopupMenuItem(value: 'delete', child: ListTile(leading: Icon(Icons.delete_outline), title: Text('Xoá'))),
                ],
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  static String _vnDate(String iso) {
    final d = DateTime.tryParse(iso);
    return d == null ? iso : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text, {required this.color, this.icon});
  final String text;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 12), const SizedBox(width: 3)],
          Text(text, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500)),
        ]),
      );
}
