import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/result/result.dart';
import '../data/catalog_repository.dart';
import '../domain/material.dart';
import '../../shops/data/saved_shops_repository.dart';
import '../../shops/presentation/saved_shop_picker.dart';
import 'material_picker_screen.dart';

/// C1 (thợ): vật liệu tự nhập (giá đại lý, hàng tồn…) — dùng khi lập dự toán như sản phẩm công bố giá.
class MyMaterialsScreen extends StatefulWidget {
  const MyMaterialsScreen({super.key, this.repo});
  final CatalogRepository? repo;

  @override
  State<MyMaterialsScreen> createState() => _MyMaterialsScreenState();
}

class _MyMaterialsScreenState extends State<MyMaterialsScreen> {
  late final CatalogRepository _repo = widget.repo ?? getIt<CatalogRepository>();
  final _tasks = getIt<BackgroundTasks>();
  /// Nhóm vật liệu + vật liệu của tôi (2 request song song, có cache).
  late final _loader = AsyncLoader<({List<MaterialCategory> cats, List<MaterialItem> items})>(
    () async {
      final (cats, mine) = await (_repo.categories(), _repo.mine()).wait;
      return switch ((cats, mine)) {
        (Ok(value: final c), Ok(value: final m)) => Ok((cats: c, items: m)),
        (Err(:final error), _) || (_, Err(:final error)) => Err(error),
      };
    },
    cacheKey: 'materials:mine',
    cache: getIt<SwrCache>(),
    tasks: getIt<BackgroundTasks>(),
    label: 'Tải vật liệu',
  );
  List<MaterialItem> get _items => _loader.data?.items ?? const [];
  List<MaterialCategory> get _cats => _loader.data?.cats ?? const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _loader.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    await _loader.load();
    if (mounted) setState(() {}); // nút "Thêm vật liệu" cần danh sách nhóm
  }

  Future<void> _edit([MaterialItem? m]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => MaterialFormDialog(repo: _repo, categories: _cats, item: m),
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
    await _tasks.run('Xoá vật liệu', (_) => _repo.deleteMine(m.id), success: (_) => 'Đã xoá "${m.name}"');
    await _load();
  }

  Future<void> _photo(MaterialItem m) async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1200);
    if (f == null) return;
    final upload = UploadController<MaterialItem>(
      tasks: _tasks,
      upload: (file, onProgress, cancel) => _repo.uploadPhoto(m.id, file.bytes, file.name, onProgress: onProgress, cancelToken: cancel),
    );
    upload.addListener(() {
      if (mounted && !upload.busy && upload.results.isNotEmpty) _load();
    });
    if (mounted) unawaited(showUploadSheet(context, upload, title: 'Ảnh "${m.name}"', retryLabel: 'Tải lại ảnh vật liệu'));
    await upload.start([UploadFile(f.name, await f.readAsBytes())], label: 'Tải ảnh vật liệu', success: (_) => 'Đã tải ảnh lên');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Vật liệu của tôi'),
          actions: [
            TextButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MaterialPickerScreen(selectMode: false))),
              icon: const Icon(Icons.menu_book_outlined),
              label: const Text('Xem công bố giá'),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          heroTag: 'fab-my-materials',
          onPressed: _cats.isEmpty ? null : _edit,
          icon: const Icon(Icons.add),
          label: const Text('Thêm vật liệu'),
        ),
        body: AsyncView(
          loader: _loader,
          skeleton: const SkeletonList.tiles(count: 4),
          builder: (_, _) => ListView(padding: const EdgeInsets.only(bottom: 88), children: [
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('Giá bạn tự nhập (vd. báo giá đại lý), chưa VAT. Báo giá cho khách sẽ ghi nguồn "Giá thợ nhập".'),
            ),
            if (_items.isEmpty)
              EmptyState(
                icon: Icons.inventory_2_outlined,
                message: 'Chưa có vật liệu nào.',
                actionLabel: _cats.isEmpty ? null : 'Thêm vật liệu',
                onAction: _cats.isEmpty ? null : _edit,
              ),
            for (final m in _items)
              Column(children: [
                MaterialCard(item: m, selectMode: false, onTap: () => _edit(m)),
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    TextButton.icon(onPressed: () => _edit(m), icon: const Icon(Icons.edit_outlined, size: 18), label: const Text('Sửa')),
                    TextButton.icon(onPressed: () => _photo(m), icon: const Icon(Icons.photo_camera_outlined, size: 18), label: const Text('Ảnh')),
                    TextButton.icon(
                      key: Key('mm-delete-${m.id}'),
                      onPressed: () => _delete(m),
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('Xoá'),
                    ),
                  ]),
                ),
              ]),
          ]),
        ),
      );
}

/// Thêm / sửa vật liệu của thợ (dùng chung: màn Vật liệu của tôi, trang quản lý vật liệu, thẻ cửa hàng C7).
/// Ô "Nhà cung cấp / đại lý" có nút chọn từ "Đại lý đã lưu".
class MaterialFormDialog extends StatefulWidget {
  const MaterialFormDialog({
    super.key,
    required this.repo,
    required this.categories,
    this.item,
    this.initialSupplier,
    this.initialNote,
    this.initialCategoryId,
    this.savedShops,
    this.catalogItem,
    this.returnItem = false,
  });
  final CatalogRepository repo;
  final List<MaterialCategory> categories;
  final MaterialItem? item;

  /// Thêm mới từ thẻ cửa hàng: điền sẵn nhà cung cấp, ghi chú (SĐT, địa chỉ), nhóm (theo từ khoá tìm ra tiệm).
  final String? initialSupplier;
  final String? initialNote;
  final String? initialCategoryId;

  /// Nguồn "Đại lý đã lưu"; mặc định lấy trong DI (không có thì ẩn nút chọn).
  final SavedShopsRepository? savedShops;
  /// C6 [3]: thông tin công bố giá để điền sẵn khi thêm mới.
  final MaterialItem? catalogItem;
  /// C6 [5]: trả vật liệu vừa lưu cho màn chọn.
  final bool returnItem;

  @override
  State<MaterialFormDialog> createState() => MaterialFormDialogState();
}

class MaterialFormDialogState extends State<MaterialFormDialog> {
  late String _cat = widget.item?.categoryId ??
      widget.catalogItem?.categoryId ??
      (widget.categories.any((c) => c.id == widget.initialCategoryId) ? widget.initialCategoryId! : null) ??
      widget.categories.firstWhere((c) => c.resourceId != null, orElse: () => widget.categories.first).id;
  late final SavedShopsRepository? _savedShops =
      widget.savedShops ?? (getIt.isRegistered<SavedShopsRepository>() ? getIt<SavedShopsRepository>() : null);
  late final _name = TextEditingController(text: (widget.item ?? widget.catalogItem)?.name);
  late final _brand = TextEditingController(text: (widget.item ?? widget.catalogItem)?.brand);
  late final _spec = TextEditingController(text: (widget.item ?? widget.catalogItem)?.spec);
  late final _price = TextEditingController(text: (widget.item ?? widget.catalogItem)?.unitPrice?.toString());
  late final _note = TextEditingController(text: widget.item?.note ?? widget.initialNote);
  late final _code = TextEditingController(text: widget.item?.code);
  late final _color = TextEditingController(text: widget.item?.color);
  late final _origin = TextEditingController(text: widget.item?.origin);
  late final _supplier = TextEditingController(text: widget.item?.supplier ?? widget.initialSupplier);
  late final _quoted = TextEditingController(text: _toVnDate(widget.item?.quotedAt));

  static String? _toVnDate(String? iso) {
    final d = iso == null ? null : DateTime.tryParse(iso);
    return d == null ? null : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }

  /// dd/mm/yyyy → yyyy-mm-dd; trống → ''; sai → null.
  static String? _toIso(String s) {
    if (s.trim().isEmpty) return '';
    final m = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(s.trim());
    if (m == null) return null;
    final d = DateTime.tryParse('${m.group(3)}-${m.group(2)!.padLeft(2, '0')}-${m.group(1)!.padLeft(2, '0')}');
    return d?.toIso8601String().substring(0, 10);
  }
  String? _error;
  bool _busy = false;

  Future<void> _pickShop() async {
    final s = await pickSavedShop(context, _savedShops!);
    if (s == null || !mounted) return;
    setState(() {
      _supplier.text = s.shop.name;
      // Ghi chú đang trống thì điền liên hệ của tiệm.
      if (_note.text.trim().isEmpty) _note.text = s.shop.contactNote;
    });
  }

  MaterialCategory get _c => widget.categories.firstWhere((c) => c.id == _cat);

  Future<void> _save() async {
    final price = int.tryParse(_price.text.replaceAll(RegExp(r'[.\s,đ]'), ''));
    if (_name.text.trim().isEmpty || price == null || price <= 0) {
      setState(() => _error = 'Cần tên và giá > 0');
      return;
    }
    final quoted = _toIso(_quoted.text);
    if (quoted == null) {
      setState(() => _error = 'Ngày báo giá dạng dd/mm/yyyy');
      return;
    }
    setState(() => _busy = true);
    final r = await getIt<BackgroundTasks>().run(
      'Lưu vật liệu',
      (_) => widget.repo.saveMine(
        id: widget.item?.id,
        categoryId: _cat,
        name: _name.text.trim(),
        brand: _brand.text.trim(),
        spec: _spec.text.trim(),
        unitPriceVnd: price,
        note: _note.text.trim(),
        code: _code.text.trim(),
        color: _color.text.trim(),
        origin: _origin.text.trim(),
        supplier: _supplier.text.trim(),
        quotedAt: quoted,
        fromCatalogId: widget.catalogItem?.id,
      ),
      success: (m) => 'Đã lưu "${m.name}"',
    );
    if (!mounted) return;
    setState(() => _busy = false);
    r.when(ok: (m) => Navigator.pop(context, widget.catalogItem != null || widget.returnItem ? m : true), err: (e) => setState(() => _error = e.message));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.item == null ? 'Thêm vật liệu' : 'Sửa vật liệu'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(
              initialValue: _cat,
              decoration: const InputDecoration(labelText: 'Nhóm'),
              items: [
                for (final c in widget.categories)
                  DropdownMenuItem(value: c.id, child: Text(c.resourceId == null ? '${c.name} (chỉ để xem)' : c.name)),
              ],
              onChanged: (v) => setState(() => _cat = v ?? _cat),
            ),
            TextField(key: const Key('mm-name'), controller: _name, decoration: const InputDecoration(labelText: 'Tên sản phẩm')),
            TextField(controller: _brand, decoration: const InputDecoration(labelText: 'Hãng / nhà sản xuất')),
            TextField(controller: _spec, decoration: const InputDecoration(labelText: 'Quy cách (kích thước, dung tích…)')),
            TextField(
              key: const Key('mm-price'),
              controller: _price,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: 'Giá (đ/${_c.unit}, chưa VAT)'),
            ),
            TextField(controller: _code, decoration: const InputDecoration(labelText: 'Mã sản phẩm')),
            TextField(controller: _color, decoration: const InputDecoration(labelText: 'Màu')),
            TextField(controller: _origin, decoration: const InputDecoration(labelText: 'Xuất xứ')),
            TextField(
              key: const Key('mm-supplier'),
              controller: _supplier,
              decoration: InputDecoration(
                labelText: 'Nhà cung cấp / đại lý',
                suffixIcon: _savedShops == null
                    ? null
                    : IconButton(
                        key: const Key('mm-pick-shop'),
                        tooltip: 'Chọn từ đại lý đã lưu',
                        icon: const Icon(Icons.storefront_outlined),
                        onPressed: _pickShop,
                      ),
              ),
            ),
            TextField(controller: _quoted, decoration: const InputDecoration(labelText: 'Ngày báo giá (dd/mm/yyyy)')),
            TextField(controller: _note, decoration: const InputDecoration(labelText: 'Ghi chú (vd. nguồn giá, điều kiện)')),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Huỷ')),
          FilledButton(onPressed: _busy ? null : _save, child: const Text('Lưu')),
        ],
      );
}
