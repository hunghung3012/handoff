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

/// C6 [1]: chi tiết vật liệu, ảnh, lịch sử giá và dự toán đang dùng.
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

  /// C6 [1]: mở ảnh vật liệu trong hộp thoại có thể phóng to.
  void _viewPhoto(String url) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        child: SizedBox(
          width: 800,
          height: 600,
          child: Stack(
            fit: StackFit.expand,
            children: [
              InteractiveViewer(child: Image.network(url, fit: BoxFit.contain)),
              Positioned(
                top: 8,
                right: 8,
                child: IconButton(
                  tooltip: 'Đóng',
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.close),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// C6 [1]: ảnh vuông giới hạn kích thước, cho phép thêm ảnh khi chưa có.
  Widget _image(MaterialItem m) {
    final scheme = Theme.of(context).colorScheme;
    final url = m.photoUrl;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 280, maxHeight: 280),
        child: AspectRatio(
          aspectRatio: 1,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: url != null && url.isNotEmpty
                ? InkWell(
                    onTap: () => _viewPhoto(url),
                    child: Image.network(url, fit: BoxFit.cover),
                  )
                : ColoredBox(
                    color: scheme.surfaceContainerHighest,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.image_outlined, size: 48, color: scheme.outline),
                        TextButton.icon(
                          onPressed: _photo,
                          icon: const Icon(Icons.add_photo_alternate_outlined),
                          label: const Text('Thêm ảnh'),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  /// C6 [1]: tóm tắt tên, nhóm, giá và nguồn giá cạnh ảnh khi đủ rộng.
  Widget _summary(MaterialItem m) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final source = m.priceSource ?? 'manual';
    final stale = isStalePrice(m);
    Widget chip(String text, Color color) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(20)),
      child: Text(text, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(m.name, style: theme.textTheme.titleLarge?.copyWith(fontSize: 20, fontWeight: FontWeight.bold)),
        if (m.category case final category?)
          Text(category, style: theme.textTheme.bodyMedium?.copyWith(color: scheme.outline)),
        if (m.unitPrice case final price?)
          Text('${vnd(price)} / ${m.unit}', style: theme.textTheme.titleLarge?.copyWith(
            color: scheme.primary, fontWeight: FontWeight.bold,
          )),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 4, children: [
          chip(priceSourceLabel[source] ?? m.sourceLabel,
              source == 'catalog' ? const Color(0xFFFFF1D6) : scheme.secondaryContainer),
          if (stale) chip('Giá cũ > 90 ngày', const Color(0xFFFFF1D6)),
        ]),
      ],
    );
  }

  /// C6 [1]: thẻ thông tin chỉ hiện các thuộc tính có giá trị.
  Widget _information(MaterialItem m) {
    final theme = Theme.of(context);
    final facts = <(String, String?)>[
      ('Nhóm', m.category), ('Mã SP', m.code), ('Hãng', m.brand), ('Quy cách', m.spec),
      ('Màu', m.color), ('Xuất xứ', m.origin), ('Nhà cung cấp', m.supplier),
      ('Ngày báo giá', m.quotedAt == null ? null : _date(m.quotedAt!)), ('Ghi chú', m.note),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Thông tin', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final (label, value) in facts)
            if (value != null && value.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 110, child: Text(label, style: TextStyle(color: theme.colorScheme.outline))),
                  Expanded(child: Text(value)),
                ]),
              ),
          Wrap(spacing: 8, children: [
            TextButton.icon(onPressed: _edit, icon: const Icon(Icons.edit_outlined), label: const Text('Sửa')),
            TextButton.icon(onPressed: _delete, icon: const Icon(Icons.delete_outline), label: const Text('Xoá')),
            TextButton.icon(onPressed: _photo, icon: const Icon(Icons.photo_camera_outlined), label: const Text('Đổi ảnh')),
          ]),
        ]),
      ),
    );
  }

  /// C6 [1]: thẻ lịch sử giá và thẻ dự toán đang dùng.
  Widget _section(String title, List<Widget> children) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        ...children,
      ]),
    ),
  );

  /// C6 [1]: bố cục một hoặc hai cột trong giới hạn chiều rộng của trang.
  Widget _content(MaterialDetail detail) {
    final m = detail.material;
    final history = _section('Lịch sử giá', [
      for (var i = 0; i < detail.priceHistory.length; i++)
        _historyRow(detail.priceHistory[i], newest: i == 0,
            previous: i + 1 < detail.priceHistory.length ? detail.priceHistory[i + 1] : null),
    ]);
    final usage = _section('Đang dùng trong dự toán', [
      if (detail.usedIn.isEmpty) const Text('Chưa dùng'),
      for (final u in detail.usedIn)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(u.projectName),
          subtitle: Text(u.estimateName ?? 'Dự toán'),
          onTap: () => context.go('/projects/${Uri.encodeComponent(u.projectId)}'),
        ),
    ]);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1080),
          child: LayoutBuilder(builder: (context, box) {
            final wide = box.maxWidth >= 840;
            final overview = Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: wide
                    ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        _image(m), const SizedBox(width: 16), Expanded(child: _summary(m)),
                      ])
                    : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        _image(m), const SizedBox(height: 16), _summary(m),
                      ]),
              ),
            );
            final left = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              overview, _information(m),
            ]);
            final right = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [history, usage]);
            return wide
                ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(flex: 5, child: left), const SizedBox(width: 16), Expanded(flex: 4, child: right),
                  ])
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [left, right]);
          }),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLowest,
      appBar: AppBar(title: const Text('Chi tiết vật liệu')),
      body: _loading && detail == null ? const SkeletonList.tiles(count: 4)
        : _error != null ? ErrorState(message: _error!, onRetry: _load)
        : detail == null ? const SizedBox.shrink() : _content(detail),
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
      trailing: percent == null || delta == 0 ? null : Text(
        '${delta > 0 ? '▲' : '▼'} $percent%',
        style: TextStyle(color: delta > 0 ? Colors.red : Colors.green),
      ),
    );
  }
}
