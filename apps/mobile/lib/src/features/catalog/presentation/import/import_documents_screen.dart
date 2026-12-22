import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../common/common.dart';
import '../../../../core/result/result.dart';
import '../../data/catalog_repository.dart';
import '../../domain/material_import.dart';

/// C6 [5]: màu nền dòng theo mức của câu hỏi AI (lỗi / cảnh báo / ghi chú).
Color _severityColor(String? severity) => switch (severity) {
  'error' => const Color(0xFFFDE8E8),
  'warning' => const Color(0xFFFFF4DB),
  _ => ColorName.primary.withValues(alpha: .10),
};

/// C6 [5]: lưới tài liệu gốc của 1 phiên nhập (2 cột, ảnh thu nhỏ + tên + loại + số dòng).
/// Mở được ngay khi file vừa tải lên, kể cả lúc AI còn đang đọc.
class ImportDocumentsScreen extends StatelessWidget {
  const ImportDocumentsScreen({
    super.key,
    required this.repo,
    required this.importId,
    required this.files,
    this.marks = const {},
  });

  final CatalogRepository repo;
  final String importId;
  final ValueNotifier<List<ImportFile>> files;

  /// Dòng có câu hỏi của AI: (fileId, bảng, dòng gốc) → mức.
  final Map<ImportRef, String?> marks;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: ColorName.white,
    appBar: const AppPageHeader(title: 'Tài liệu gốc'),
    body: ValueListenableBuilder(
      valueListenable: files,
      builder: (_, list, _) => list.isEmpty
          ? const Center(child: AppText('Chưa có tài liệu nào.', textColor: ColorName.gray77))
          : GridView.builder(
              key: const Key('import-docs-grid'),
              padding: EdgeInsets.all(16.w),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 12.w,
                mainAxisSpacing: 12.h,
                childAspectRatio: 0.78,
              ),
              itemCount: list.length,
              itemBuilder: (_, i) => _DocCard(
                file: list[i],
                onTap: () => openImportDocument(context, repo: repo, importId: importId, file: list[i], marks: marks),
              ),
            ),
    ),
  );
}

/// C6 [5]: mở chi tiết 1 tài liệu; có [highlight] thì cuộn tới dòng đó và tô sáng.
Future<void> openImportDocument(
  BuildContext context, {
  required CatalogRepository repo,
  required String importId,
  required ImportFile file,
  Map<ImportRef, String?> marks = const {},
  ImportRef? highlight,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) =>
        ImportDocumentDetailScreen(repo: repo, importId: importId, file: file, marks: marks, highlight: highlight),
  ),
);

class _DocCard extends StatelessWidget {
  const _DocCard({required this.file, required this.onTap});
  final ImportFile file;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final rows = file.document?.sheets.fold<int>(0, (n, s) => n + s.rows.length);
    final status = switch (file.status) {
      ImportFileStatus.uploaded || ImportFileStatus.extracting => 'Đang đọc…',
      ImportFileStatus.failed => 'Không đọc được',
      ImportFileStatus.ready => rows == null ? 'Đã đọc' : '$rows dòng',
    };
    return InkWell(
      key: Key('import-doc-${file.id}'),
      borderRadius: BorderRadius.circular(14.r),
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: ColorName.white,
          borderRadius: BorderRadius.circular(14.r),
          border: Border.all(color: ColorName.grayE8),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 8, offset: const Offset(0, 2)),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _Thumb(file: file)),
            Padding(
              padding: EdgeInsets.fromLTRB(10.w, 8.h, 10.w, 10.h),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 3.h,
                children: [
                  AppText(
                    file.name,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Row(
                    children: [
                      Container(
                        padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 1.h),
                        decoration: BoxDecoration(
                          color: ColorName.primary.withValues(alpha: .1),
                          borderRadius: BorderRadius.circular(6.r),
                        ),
                        child: AppText(
                          file.extension.toUpperCase(),
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          textColor: ColorName.primary,
                        ),
                      ),
                      SizedBox(width: 6.w),
                      Expanded(
                        child: AppText(
                          status,
                          fontSize: 11.5,
                          textAlign: TextAlign.left,
                          textColor: file.status == ImportFileStatus.failed
                              ? Theme.of(context).colorScheme.error
                              : ColorName.gray77,
                          maxLines: 1,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Ảnh / PDF: ảnh thu nhỏ của Cloudinary. Excel / CSV: vẽ vài dòng đầu của bảng đã đọc.
class _Thumb extends StatelessWidget {
  const _Thumb({required this.file});
  final ImportFile file;

  @override
  Widget build(BuildContext context) {
    final bg = ColorName.grayF3;
    if (file.thumbnailUrl case final url?) {
      return ColoredBox(
        color: bg,
        child: Image.network(url, fit: BoxFit.cover, errorBuilder: (_, _, _) => _icon()),
      );
    }
    final sheet = file.document?.sheets.firstOrNull;
    if (sheet == null || sheet.rows.isEmpty) return ColoredBox(color: bg, child: _icon());
    final rows = sheet.rows.take(6).toList();
    return Container(
      color: bg,
      padding: EdgeInsets.all(8.w),
      child: Container(
        color: ColorName.white,
        child: Column(
          children: [
            for (final (i, r) in rows.indexed)
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: i == 0 ? ColorName.primary.withValues(alpha: .08) : null,
                    border: Border(bottom: BorderSide(color: ColorName.grayE8, width: .5)),
                  ),
                  child: Row(
                    children: [
                      for (final c in r.take(3))
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.symmetric(horizontal: 3.w),
                            child: Text(
                              c,
                              maxLines: 1,
                              overflow: TextOverflow.clip,
                              style: TextStyle(fontSize: 7.sp, color: ColorName.gray55),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _icon() => Center(
    child: Icon(
      file.spreadsheet
          ? Icons.table_chart_outlined
          : file.extension == 'pdf'
          ? Icons.picture_as_pdf_outlined
          : Icons.image_outlined,
      size: 40.sp,
      color: ColorName.gray99,
    ),
  );
}

/// C6 [5]: chi tiết 1 tài liệu: ảnh / PDF xem ảnh phóng to được + mở bản gốc; bảng đã đọc theo từng sheet,
/// dòng có câu hỏi tô màu theo mức, mở từ câu hỏi thì cuộn tới đúng dòng và tô sáng.
class ImportDocumentDetailScreen extends StatefulWidget {
  const ImportDocumentDetailScreen({
    super.key,
    required this.repo,
    required this.importId,
    required this.file,
    this.marks = const {},
    this.highlight,
  });

  final CatalogRepository repo;
  final String importId;
  final ImportFile file;
  final Map<ImportRef, String?> marks;
  final ImportRef? highlight;

  @override
  State<ImportDocumentDetailScreen> createState() => _ImportDocumentDetailScreenState();
}

class _ImportDocumentDetailScreenState extends State<ImportDocumentDetailScreen> {
  late ImportFile _file = widget.file;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Lấy URL ký mới + bảng đã đọc của riêng file này.
  Future<void> _load() async {
    final r = await widget.repo.importFile(widget.importId, widget.file.id);
    if (!mounted) return;
    setState(() {
      _loading = false;
      switch (r) {
        case Ok(:final value):
          _file = value;
        case Err(:final error):
          _error = error.message;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final sheets = _file.document?.sheets ?? const <ImportSheet>[];
    final visual = _file.thumbnailUrl != null && !_file.spreadsheet;
    final tabs = [if (visual) 'Bản gốc', for (final s in sheets) s.name];
    final initial = switch (widget.highlight) {
      final h? when h.tableIndex < sheets.length => h.tableIndex + (visual ? 1 : 0),
      _ => 0,
    };
    return DefaultTabController(
      key: ValueKey(tabs.length),
      length: tabs.isEmpty ? 1 : tabs.length,
      initialIndex: tabs.isEmpty ? 0 : initial,
      child: Scaffold(
        backgroundColor: ColorName.white,
        appBar: AppPageHeader(
          title: _file.name,
          actions: [
            if (_file.storageUrl != null)
              AppCircleButton(
                key: const Key('import-doc-open-original'),
                icon: Icon(Icons.open_in_new, size: 18.sp, color: ColorName.gray55),
                padding: 9.w,
                onTap: () => launchUrl(Uri.parse(_file.storageUrl!), mode: LaunchMode.externalApplication),
              ),
          ],
        ),
        body: Column(
          children: [
            if (tabs.length > 1)
              TabBar(
                isScrollable: true,
                labelColor: ColorName.primary,
                indicatorColor: ColorName.primary,
                tabs: [for (final t in tabs) Tab(text: t)],
              ),
            if (_error != null)
              Padding(
                padding: EdgeInsets.all(12.w),
                child: AppText(_error, textColor: Theme.of(context).colorScheme.error),
              ),
            Expanded(
              child: tabs.isEmpty
                  ? Center(
                      child: _loading || _file.reading
                          ? const CircularProgressIndicator()
                          : AppText(_file.error ?? 'Chưa đọc được nội dung tài liệu này.', textColor: ColorName.gray77),
                    )
                  : TabBarView(
                      children: [
                        if (visual)
                          InteractiveViewer(
                            key: const Key('import-doc-zoom'),
                            maxScale: 5,
                            child: Center(child: Image.network(_file.thumbnailUrl!, fit: BoxFit.contain)),
                          ),
                        for (final (i, s) in sheets.indexed)
                          _SheetTable(
                            sheet: s,
                            marks: {
                              for (final e in widget.marks.entries)
                                if (e.key.fileId == _file.id && e.key.tableIndex == i) e.key.row: e.value,
                            },
                            highlightRow: widget.highlight?.fileId == _file.id && widget.highlight?.tableIndex == i
                                ? widget.highlight!.row
                                : null,
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bảng thô 1 sheet: cột số dòng gốc đầu tiên, cuộn ngang, chiều cao dòng cố định để cuộn chính xác tới dòng.
class _SheetTable extends StatefulWidget {
  const _SheetTable({required this.sheet, required this.marks, this.highlightRow});
  final ImportSheet sheet;
  final Map<int, String?> marks;
  final int? highlightRow;

  @override
  State<_SheetTable> createState() => _SheetTableState();
}

class _SheetTableState extends State<_SheetTable> {
  final _scroll = ScrollController();
  static const _rowH = 40.0;
  static const _numW = 52.0;
  static const _colW = 150.0;

  @override
  void initState() {
    super.initState();
    final target = widget.highlightRow;
    if (target != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final i = [for (var k = 0; k < widget.sheet.rows.length; k++) widget.sheet.rowNumber(k)].indexOf(target);
        if (i < 0 || !_scroll.hasClients) return;
        _scroll.jumpTo((i * _rowH - 2 * _rowH).clamp(0, _scroll.position.maxScrollExtent));
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = widget.sheet.rows;
    final cols = rows.fold<int>(0, (n, r) => r.length > n ? r.length : n);
    final width = _numW + cols * _colW + 3; // +3: viền trái của dòng tô sáng
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SizedBox(
        width: width,
        child: ListView.builder(
          key: const Key('import-doc-table'),
          controller: _scroll,
          itemExtent: _rowH,
          itemCount: rows.length,
          itemBuilder: (_, i) {
            final number = widget.sheet.rowNumber(i);
            final hit = widget.highlightRow == number;
            final mark = widget.marks.containsKey(number);
            return Container(
              key: Key('import-doc-row-$number'),
              decoration: BoxDecoration(
                color: hit
                    ? ColorName.primary.withValues(alpha: .22)
                    : mark
                    ? _severityColor(widget.marks[number])
                    : i.isEven
                    ? ColorName.white
                    : ColorName.grayF3.withValues(alpha: .6),
                border: Border(
                  bottom: BorderSide(color: ColorName.grayE8, width: .6),
                  left: hit ? const BorderSide(color: ColorName.primary, width: 3) : BorderSide.none,
                ),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: _numW,
                    child: AppText('R$number', fontSize: 11, textColor: ColorName.gray77, fontWeight: FontWeight.w500),
                  ),
                  for (var c = 0; c < cols; c++)
                    Container(
                      key: widget.sheet.uncertain.contains((i, c)) ? Key('import-doc-unsure-$number-$c') : null,
                      width: _colW,
                      height: _rowH,
                      alignment: Alignment.centerLeft,
                      // C6 [5b]: ô đọc từ ảnh chụp chưa chắc: nền vàng + viền chấm để thợ soát lại.
                      decoration: widget.sheet.uncertain.contains((i, c))
                          ? BoxDecoration(
                              color: const Color(0xFFFFF4DB),
                              border: Border.all(color: const Color(0xFFF59E0B), width: .8),
                            )
                          : null,
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8.w),
                        child: Text(
                          c < rows[i].length ? rows[i][c] : '',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5.sp, color: ColorName.black07, height: 1.2),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
