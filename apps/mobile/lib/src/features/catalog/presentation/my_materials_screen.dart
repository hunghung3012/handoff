import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/result/result.dart';
import '../data/catalog_repository.dart';
import '../domain/material.dart';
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
      builder: (_) => _MaterialForm(repo: _repo, categories: _cats, item: m),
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

class _MaterialForm extends StatefulWidget {
  const _MaterialForm({required this.repo, required this.categories, this.item});
  final CatalogRepository repo;
  final List<MaterialCategory> categories;
  final MaterialItem? item;

  @override
  State<_MaterialForm> createState() => _MaterialFormState();
}

class _MaterialFormState extends State<_MaterialForm> {
  late String _cat = widget.item?.categoryId ?? widget.categories.firstWhere((c) => c.resourceId != null, orElse: () => widget.categories.first).id;
  late final _name = TextEditingController(text: widget.item?.name);
  late final _brand = TextEditingController(text: widget.item?.brand);
  late final _spec = TextEditingController(text: widget.item?.spec);
  late final _price = TextEditingController(text: widget.item?.unitPrice?.toString());
  late final _note = TextEditingController(text: widget.item?.note);
  String? _error;
  bool _busy = false;

  MaterialCategory get _c => widget.categories.firstWhere((c) => c.id == _cat);

  Future<void> _save() async {
    final price = int.tryParse(_price.text.replaceAll(RegExp(r'[.\s,đ]'), ''));
    if (_name.text.trim().isEmpty || price == null || price <= 0) {
      setState(() => _error = 'Cần tên và giá > 0');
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
      ),
      success: (m) => 'Đã lưu "${m.name}"',
    );
    if (!mounted) return;
    setState(() => _busy = false);
    r.when(ok: (_) => Navigator.pop(context, true), err: (e) => setState(() => _error = e.message));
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
            TextField(controller: _note, decoration: const InputDecoration(labelText: 'Nguồn giá (vd. báo giá đại lý X ngày …)')),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Huỷ')),
          FilledButton(onPressed: _busy ? null : _save, child: const Text('Lưu')),
        ],
      );
}
