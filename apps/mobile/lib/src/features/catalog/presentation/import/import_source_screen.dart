import 'package:flutter/material.dart';

import '../../../../common/common.dart';
import '../../../../core/result/result.dart';
import '../../data/catalog_repository.dart';
import '../../domain/material_import.dart';

/// C6 [4]: màn "File gốc" hiện các bảng thô đã đọc từ file (tab theo sheet/bảng, số dòng R1, R2… và cột A, B, C…).
class ImportSourceScreen extends StatefulWidget {
  const ImportSourceScreen({super.key, required this.repo, required this.sessionId, required this.filename});

  final CatalogRepository repo;
  final String sessionId;
  final String filename;

  @override
  State<ImportSourceScreen> createState() => _ImportSourceScreenState();
}

class _ImportSourceScreenState extends State<ImportSourceScreen> {
  ImportSource? _src;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final r = await widget.repo.importSource(widget.sessionId);
    if (!mounted) return;
    setState(() {
      _loading = false;
      switch (r) {
        case Ok(:final value):
          _src = value;
        case Err(:final error):
          _error = error.message;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final src = _src;
    final body = _loading
        ? const SkeletonList.tiles(count: 6)
        : _error != null
        ? ErrorState(message: _error!, onRetry: _load)
        : src == null || src.sheets.isEmpty
        ? const Center(child: Text('Không có bảng dữ liệu trong file'))
        : _SourceBody(source: src);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('File gốc', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600)),
            Text(widget.filename, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: scheme.outline)),
          ],
        ),
      ),
      body: body,
    );
  }
}

class _SourceBody extends StatelessWidget {
  const _SourceBody({required this.source});
  final ImportSource source;

  @override
  Widget build(BuildContext context) {
    final sheets = source.sheets;
    final banner = source.truncated
        ? Container(
            width: double.infinity,
            color: const Color(0xFFFEF3C7),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: const Row(
              children: [
                Icon(Icons.warning_amber_rounded, size: 18, color: Color(0xFFB45309)),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'File dài, chỉ đọc 300 dòng / 10 trang đầu',
                    style: TextStyle(fontSize: 13, color: Color(0xFF92400E)),
                  ),
                ),
              ],
            ),
          )
        : null;

    if (sheets.length == 1) {
      return Column(
        children: [
          ?banner,
          Expanded(child: _SheetGrid(sheet: sheets.first)),
        ],
      );
    }
    return DefaultTabController(
      length: sheets.length,
      child: Column(
        children: [
          ?banner,
          TabBar(isScrollable: true, tabs: [for (final s in sheets) Tab(text: s.name)]),
          Expanded(
            child: TabBarView(children: [for (final s in sheets) _SheetGrid(sheet: s)]),
          ),
        ],
      ),
    );
  }
}

class _SheetGrid extends StatelessWidget {
  const _SheetGrid({required this.sheet});
  final ImportSheet sheet;

  static String _colLabel(int index) {
    var n = index;
    var label = '';
    do {
      label = String.fromCharCode(65 + (n % 26)) + label;
      n = n ~/ 26 - 1;
    } while (n >= 0);
    return label;
  }

  void _showCell(BuildContext context, int rowNo, int colIdx, String text) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('R$rowNo · Cột ${_colLabel(colIdx)}'),
        content: SelectableText(text),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Đóng'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colCount = sheet.rows.fold<int>(0, (m, r) => r.length > m ? r.length : m);
    if (colCount == 0) return const Center(child: Text('Bảng trống'));

    final border = BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7));
    return Scrollbar(
      child: SingleChildScrollView(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(12),
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            columnWidths: const {0: FixedColumnWidth(54)},
            border: TableBorder(
              top: border,
              bottom: border,
              left: border,
              right: border,
              horizontalInside: border,
              verticalInside: border,
            ),
            children: [
              TableRow(
                decoration: BoxDecoration(color: scheme.surfaceContainerHigh),
                children: [
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    child: Text('#', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                  ),
                  for (var c = 0; c < colCount; c++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      child: Text(
                        _colLabel(c),
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                      ),
                    ),
                ],
              ),
              for (var r = 0; r < sheet.rows.length; r++)
                TableRow(
                  children: [
                    Container(
                      color: scheme.surfaceContainerLow,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                      child: Text(
                        'R${r + 1}',
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12, color: scheme.outline),
                      ),
                    ),
                    for (var c = 0; c < colCount; c++)
                      () {
                        final val = c < sheet.rows[r].length ? sheet.rows[r][c] : '';
                        return InkWell(
                          onTap: val.isEmpty ? null : () => _showCell(context, r + 1, c, val),
                          child: Tooltip(
                            message: val,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minWidth: 72, maxWidth: 220),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                child: Text(
                                  val,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                            ),
                          ),
                        );
                      }(),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
