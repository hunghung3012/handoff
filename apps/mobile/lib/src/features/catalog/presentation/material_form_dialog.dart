import 'package:flutter/material.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../data/catalog_repository.dart';
import '../domain/material.dart';
import '../../shops/data/saved_shops_repository.dart';
import '../../shops/presentation/saved_shop_picker.dart';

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
            const SizedBox(height: UIConst.fieldGap),
            TextField(key: const Key('mm-name'), controller: _name, decoration: const InputDecoration(labelText: 'Tên sản phẩm')),
            const SizedBox(height: UIConst.fieldGap),
            TextField(controller: _brand, decoration: const InputDecoration(labelText: 'Hãng / nhà sản xuất')),
            const SizedBox(height: UIConst.fieldGap),
            TextField(controller: _spec, decoration: const InputDecoration(labelText: 'Quy cách (kích thước, dung tích…)')),
            const SizedBox(height: UIConst.fieldGap),
            TextField(
              key: const Key('mm-price'),
              controller: _price,
              keyboardType: TextInputType.number,
              /// C6 [2]: giá từ Sở XD do hệ thống cung cấp khi thêm mới.
              readOnly: widget.catalogItem != null,
              style: widget.catalogItem == null ? null : TextStyle(color: Theme.of(context).colorScheme.outline),
              decoration: InputDecoration(
                labelText: 'Giá (đ/${_c.unit}, chưa VAT)',
                helperText: widget.catalogItem == null ? null
                    : 'Giá công bố Sở XD, lấy từ hệ thống. Muốn dùng giá khác: thêm xong bấm Sửa.',
                helperMaxLines: 4,
              ),
            ),
            const SizedBox(height: UIConst.fieldGap),
            TextField(controller: _code, decoration: const InputDecoration(labelText: 'Mã sản phẩm')),
            const SizedBox(height: UIConst.fieldGap),
            TextField(controller: _color, decoration: const InputDecoration(labelText: 'Màu')),
            const SizedBox(height: UIConst.fieldGap),
            TextField(controller: _origin, decoration: const InputDecoration(labelText: 'Xuất xứ')),
            const SizedBox(height: UIConst.fieldGap),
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
            const SizedBox(height: UIConst.fieldGap),
            TextField(controller: _quoted, decoration: const InputDecoration(labelText: 'Ngày báo giá (dd/mm/yyyy)')),
            const SizedBox(height: UIConst.fieldGap),
            TextField(controller: _note, decoration: const InputDecoration(labelText: 'Ghi chú (vd. nguồn giá, điều kiện)')),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
          FilledButton(onPressed: _busy ? null : _save, child: const Text('Lưu')),
        ],
      );
}
