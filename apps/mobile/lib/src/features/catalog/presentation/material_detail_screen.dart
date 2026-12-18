import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/result/result.dart';
import '../data/catalog_repository.dart';
import '../domain/material.dart';
import '../domain/material_import.dart';
import 'material_form_dialog.dart';

/// C6 [4]: chi tiết, lịch sử giá và dự toán sử dụng vật liệu.
class MaterialDetailScreen extends StatefulWidget {
  const MaterialDetailScreen({super.key, required this.id, this.repo});
  final String id;
  final CatalogRepository? repo;

  @override
  State<MaterialDetailScreen> createState() => _MaterialDetailScreenState();
}

class _MaterialDetailScreenState extends State<MaterialDetailScreen> {
  late final _repo = widget.repo ?? getIt<CatalogRepository>();
  MaterialDetail? _detail;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    final r = await _repo.materialDetail(widget.id);
    if (!mounted) return;
    setState(() {
      _loading = false;
      switch (r) {
        case Ok(:final value): _detail = value;
        case Err(:final error): _error = error.message;
      }
    });
  }

  Future<void> _edit() async {
    final cats = await _repo.categories();
    if (!mounted) return;
    if (cats case Err(:final error)) {
      context.toast(error.message);
      return;
    }
    final saved = await showDialog<bool>(context: context, builder: (_) => MaterialFormDialog(
      repo: _repo, categories: (cats as Ok<List<MaterialCategory>>).value, item: _detail!.material,
    ));
    if (saved == true && mounted) await _load();
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Xoá vật liệu?'),
      content: Text('Xoá "${_detail!.material.name}" và lịch sử giá?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Xoá')),
      ],
    ));
    if (ok != true || !mounted) return;
    final r = await getIt<BackgroundTasks>().run('Xoá vật liệu', (_) => _repo.deleteMine(widget.id), success: (_) => 'Đã xoá vật liệu');
    if (r is Ok && mounted) Navigator.pop(context, true);
  }

  Future<void> _photo() async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1200);
    if (f == null || !mounted) return;
    final bytes = await f.readAsBytes();
    final r = await getIt<BackgroundTasks>().run('Tải ảnh vật liệu',
      (p) => _repo.uploadPhoto(widget.id, bytes, f.name, onProgress: p), success: (_) => 'Đã tải ảnh lên');
    if (r is Ok && mounted) await _load();
  }

  static String _date(String s) {
    final d = DateTime.tryParse(s);
    return d == null ? s : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    return Scaffold(
      appBar: AppBar(title: const Text('Chi tiết vật liệu')),
      body: _loading && detail == null ? const SkeletonList.tiles(count: 4)
        : _error != null ? ErrorState(message: _error!, onRetry: _load)
        : detail == null ? const SizedBox.shrink()
        : ListView(padding: const EdgeInsets.all(16), children: [
          if (detail.material.photoUrl case final url?)
            ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.network(url, height: 200, fit: BoxFit.cover)),
          Text(detail.material.name, style: Theme.of(context).textTheme.headlineSmall),
          for (final value in [
            detail.material.category, detail.material.brand, detail.material.spec, detail.material.code,
            detail.material.color, detail.material.origin, detail.material.supplier, detail.material.sourceLabel,
          ])
            if (value != null && value.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text(value)),
          if (detail.material.unitPrice case final price?) Text('${vnd(price)} / ${detail.material.unit}'),
          Wrap(spacing: 8, children: [
            TextButton.icon(onPressed: _edit, icon: const Icon(Icons.edit_outlined), label: const Text('Sửa')),
            TextButton.icon(onPressed: _delete, icon: const Icon(Icons.delete_outline), label: const Text('Xoá')),
            TextButton.icon(onPressed: _photo, icon: const Icon(Icons.photo_camera_outlined), label: const Text('Đổi ảnh')),
          ]),
          const Divider(),
          Text('Lịch sử giá', style: Theme.of(context).textTheme.titleLarge),
          for (var i = 0; i < detail.priceHistory.length; i++)
            _historyRow(detail.priceHistory[i], newest: i == 0,
              previous: i + 1 < detail.priceHistory.length ? detail.priceHistory[i + 1] : null),
          const Divider(),
          Text('Đang dùng trong dự toán', style: Theme.of(context).textTheme.titleLarge),
          if (detail.usedIn.isEmpty) const Text('Chưa dùng'),
          for (final u in detail.usedIn)
            ListTile(title: Text(u.projectName), subtitle: Text(u.estimateName ?? 'Dự toán'),
              onTap: () => context.go('/projects/${Uri.encodeComponent(u.projectId)}')),
        ]),
    );
  }

  Widget _historyRow(PriceEntry entry, {required bool newest, required PriceEntry? previous}) {
    final old = previous?.unitPriceVnd;
    final delta = old == null ? 0 : entry.unitPriceVnd - old;
    final percent = old == null || old <= 0 ? null : (delta.abs() * 100 + old ~/ 2) ~/ old;
    const viaLabels = {'manual': 'Thêm tay', 'template': 'File mẫu', 'ai': 'Qua AI', 'catalog': 'Sở XD'};
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(vnd(entry.unitPriceVnd), style: TextStyle(fontWeight: newest ? FontWeight.bold : FontWeight.normal)),
      subtitle: Text([_date(entry.quotedAt ?? entry.createdAt), priceSourceLabel[entry.priceSource] ?? entry.priceSource,
        viaLabels[entry.via] ?? entry.via, ?entry.supplier].join(' · ')),
      trailing: percent == null || delta == 0 ? null : Text('${delta > 0 ? '▲' : '▼'} $percent%'),
    );
  }
}
