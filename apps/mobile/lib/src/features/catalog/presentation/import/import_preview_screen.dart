import 'package:flutter/material.dart';

import '../../../../common/common.dart';
import '../../../../core/di/injector.dart';
import '../../../../core/result/result.dart';
import '../../data/catalog_repository.dart';
import '../../domain/material.dart';
import '../../domain/material_import.dart';
import 'import_source_screen.dart';

/// Bảng xem trước trước khi nhập (theo mẫu / qua AI). Dòng lỗi không chọn được; ô AI điền tô vàng để soát.
/// Bấm Nhập → server nhập đúng các dòng nó đã kiểm (không nhận dữ liệu bảng từ app). Pop(true) khi đã nhập.
class ImportPreviewScreen extends StatefulWidget {
  const ImportPreviewScreen({super.key, required this.repo, required this.session, required this.categories});
  final CatalogRepository repo;
  final ImportSession session;
  final List<MaterialCategory> categories;

  @override
  State<ImportPreviewScreen> createState() => _ImportPreviewScreenState();
}

class _ImportPreviewScreenState extends State<ImportPreviewScreen> {
  late final Set<String> _skip = {};
  bool _busy = false;

  List<ImportRow> get _rows => widget.session.rows;
  int get _selected => _rows.where((r) => r.ok && !_skip.contains(r.ref)).length;

  String _cat(String? id) => widget.categories.where((c) => c.id == id).map((c) => c.name).firstOrNull ?? (id ?? '–');

  Future<void> _commit() async {
    setState(() => _busy = true);
    final r = await getIt<BackgroundTasks>().run(
      'Nhập vật liệu',
      (_) => widget.repo.commitImport(widget.session.id, skipRefs: _skip.toList()),
      success: (x) => 'Đã nhập: ${x.created} mới, ${x.updated} cập nhật giá',
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (r case Ok(:final value)) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.check_circle, color: Color(0xFF15803D), size: 40),
          title: const Text('Đã nhập vào "Của tôi"'),
          content: Text('${value.created} vật liệu mới, ${value.updated} vật liệu đã có được cập nhật giá'
              '${value.skipped > 0 ? ', ${value.skipped} dòng bỏ qua' : ''}.'),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Xong'))],
        ),
      );
      if (mounted) Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = widget.session;
    final bad = s.total - s.okCount;
    return Scaffold(
      appBar: AppBar(
        title: Text(s.isAi ? 'Bảng AI đã chuẩn bị' : 'Xem trước dữ liệu'),
        actions: [
          if (s.hasSource)
            TextButton.icon(
              key: const Key('preview-open-source'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ImportSourceScreen(repo: widget.repo, sessionId: s.id, filename: s.filename),
                ),
              ),
              icon: const Icon(Icons.description_outlined, size: 18),
              label: const Text('File gốc'),
            ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(22),
          child: Padding(
            padding: const EdgeInsets.only(left: 16, bottom: 6),
            child: Align(alignment: Alignment.centerLeft, child: Text(s.filename, style: TextStyle(color: scheme.outline, fontSize: 12.5))),
          ),
        ),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            _Stat(icon: Icons.list_alt, label: '${s.total} dòng', color: scheme.secondaryContainer),
            _Stat(icon: Icons.check_circle_outline, label: '${s.okCount} nhập được', color: const Color(0xFFDCFCE7)),
            if (bad > 0) _Stat(icon: Icons.error_outline, label: '$bad còn lỗi (không nhập)', color: const Color(0xFFFEE2E2)),
            if (s.isAi) const _Stat(icon: Icons.auto_awesome, label: 'Ô vàng = AI điền, hãy soát', color: Color(0xFFFEF3C7)),
          ]),
        ),
        for (final w in s.warnings)
          Container(
            margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const Color(0xFFFFF7ED), borderRadius: BorderRadius.circular(10)),
            child: Row(children: [const Icon(Icons.history, size: 18, color: Color(0xFFB45309)), const SizedBox(width: 8), Expanded(child: Text(w))]),
          ),
        Expanded(
          child: Scrollbar(
            child: SingleChildScrollView(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.all(12),
                child: DataTable(
                  headingRowColor: WidgetStatePropertyAll(scheme.surfaceContainerHigh),
                  dataRowMinHeight: 44,
                  dataRowMaxHeight: 72,
                  columnSpacing: 18,
                  columns: const [
                    DataColumn(label: Text('Nhập')),
                    DataColumn(label: Text('Dòng')),
                    DataColumn(label: Text('Tên vật liệu')),
                    DataColumn(label: Text('Nhóm')),
                    DataColumn(label: Text('Đơn giá'), numeric: true),
                    DataColumn(label: Text('Nguồn giá')),
                    DataColumn(label: Text('Mã SP')),
                    DataColumn(label: Text('Hãng')),
                    DataColumn(label: Text('Quy cách')),
                    DataColumn(label: Text('Màu')),
                    DataColumn(label: Text('Xuất xứ')),
                    DataColumn(label: Text('Nhà cung cấp')),
                    DataColumn(label: Text('Ngày BG')),
                    DataColumn(label: Text('Ghi chú')),
                    DataColumn(label: Text('Lỗi / lưu ý')),
                  ],
                  rows: [for (final r in _rows) _row(r, scheme)],
                ),
              ),
            ),
          ),
        ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            key: const Key('import-commit'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _busy || _selected == 0 || s.committed ? null : _commit,
            icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.download_done),
            label: Text(s.committed ? 'Đã nhập' : 'Nhập $_selected vật liệu vào "Của tôi"'),
          ),
        ),
      ),
    );
  }

  DataRow _row(ImportRow r, ColorScheme scheme) {
    DataCell cell(String field, String? v, {bool bold = false}) {
      final ai = r.aiFilled.contains(field);
      final text = Text(v == null || v.isEmpty ? '–' : v,
          style: TextStyle(fontWeight: bold ? FontWeight.w600 : null, color: v == null ? scheme.outline : null));
      return DataCell(ai
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(6)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.auto_awesome, size: 12, color: Color(0xFFB45309)), const SizedBox(width: 3), text]),
            )
          : ConstrainedBox(constraints: const BoxConstraints(maxWidth: 220), child: text));
    }

    final selected = r.ok && !_skip.contains(r.ref);
    final problems = [...r.issues, ...r.notes];
    return DataRow(
      color: WidgetStatePropertyAll(r.ok ? null : const Color(0xFFFEF2F2)),
      cells: [
        DataCell(Checkbox(
          value: selected,
          onChanged: r.ok ? (v) => setState(() => v == true ? _skip.remove(r.ref) : _skip.add(r.ref)) : null,
        )),
        DataCell(Text(r.where, style: TextStyle(fontSize: 12, color: scheme.outline))),
        cell('name', r.name, bold: true),
        cell('category_id', widget.categories.isEmpty ? r.categoryId : _cat(r.categoryId)),
        cell('unit_price_vnd', r.unitPriceVnd == null ? null : '${vnd(r.unitPriceVnd)}/${r.unit ?? ''}', bold: true),
        DataCell(Text(priceSourceLabel[r.priceSource] ?? '–', style: const TextStyle(fontSize: 12.5))),
        cell('code', r.code),
        cell('brand', r.brand),
        cell('spec', r.spec),
        cell('color', r.color),
        cell('origin', r.origin),
        cell('supplier', r.supplier),
        cell('quoted_at', r.quotedAt),
        cell('note', r.note),
        DataCell(problems.isEmpty
            ? const Icon(Icons.check, color: Color(0xFF15803D), size: 18)
            : ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 280),
                child: Text(problems.join('\n'),
                    style: TextStyle(fontSize: 12, color: r.issues.isNotEmpty ? scheme.error : const Color(0xFFB45309))),
              )),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.icon, required this.label, required this.color});
  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 16), const SizedBox(width: 5), Text(label, style: const TextStyle(fontSize: 13))]),
      );
}
