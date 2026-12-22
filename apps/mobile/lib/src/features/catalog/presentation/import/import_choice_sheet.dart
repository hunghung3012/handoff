import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../../common/common.dart';
import '../../../../common/utils/download/save_file.dart';
import '../../../../core/di/injector.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/result/result.dart';
import '../../../direct_chat/data/chat_socket.dart';
import '../../data/catalog_repository.dart';
import '../../domain/material.dart';
import '../../domain/material_import.dart';
import 'ai_import_screen.dart';
import 'import_preview_screen.dart';

/// Chọn file Excel / CSV / PDF (có chữ). Test truyền hàm giả.
typedef PickImportFile = Future<(Uint8List, String)?> Function();

/// C6 [3]: mở trực tiếp một cách nhập từ menu Thêm.
Future<bool> startMaterialImport(BuildContext context, {
  required CatalogRepository repo,
  required List<MaterialCategory> categories,
  required bool ai,
  PickImportFile pick = pickImportFile,
}) => _ImportChoice(repo: repo, categories: categories, pick: pick)._start(context, ai: ai);

Future<(Uint8List, String)?> pickImportFile() async {
  final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['xlsx', 'csv', 'pdf']);
  if (files.isEmpty) return null;
  return (await files.first.readAsBytes(), files.first.name);
}

/// Nút Import ở tab "Của tôi": 2 cách nhập. Trả true nếu đã nhập vật liệu (để tải lại danh sách).
Future<bool?> showImportChoiceSheet(
  BuildContext context, {
  required CatalogRepository repo,
  required List<MaterialCategory> categories,
  PickImportFile pick = pickImportFile,
}) =>
    showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => _ImportChoice(repo: repo, categories: categories, pick: pick),
    );

class _ImportChoice extends StatelessWidget {
  const _ImportChoice({required this.repo, required this.categories, required this.pick});
  final CatalogRepository repo;
  final List<MaterialCategory> categories;
  final PickImportFile pick;

  /// C6 [5]: chỉ luồng theo mẫu mới yêu cầu file trước khi mở màn.
  Future<bool> _start(BuildContext context, {required bool ai}) async {
    if (ai) {
      final result = await repo.createAiImport();
      if (!context.mounted) return false;
      if (result case Err(:final error)) {
        context.toast(error.message);
        return false;
      }
      return await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => AiImportScreen(repo: repo, categories: categories,
          session: (result as Ok<ImportSession>).value, realtime: getIt<ChatRealtime>()),
      )) ?? false;
    }
    final f = await pick();
    if (f == null || !context.mounted) return false;
    final r = await getIt<BackgroundTasks>().run('Đọc file ${f.$2}', (p) => repo.startImport('template', f.$1, f.$2, onProgress: p));
    if (!context.mounted || r is! Ok<ImportSession>) return false;
    final s = r.value;
    if (s.errors.isNotEmpty) {
      await showDialog<void>(context: context, builder: (_) => TemplateErrorsDialog(session: s));
      return false;
    }
    return await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => ImportPreviewScreen(repo: repo, session: s, categories: categories),
    )) ?? false;
  }

  Future<void> _template(BuildContext context) async {
    final done = await _start(context, ai: false);
    if (done && context.mounted) Navigator.pop(context, true);
  }

  Future<void> _ai(BuildContext context) async {
    final done = await _start(context, ai: true);
    if (done && context.mounted) Navigator.pop(context, true);
  }

  Future<void> _downloadTemplate(BuildContext context) async {
    await getIt<BackgroundTasks>().run<String>(
      'Tải file mẫu',
      (_) async => switch (await repo.importTemplate()) {
        Ok(:final value) => switch (await saveBytes(value, 'mau-nhap-vat-lieu.xlsx',
              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')) {
            null => const Ok('mau-nhap-vat-lieu.xlsx'),
            final err => Err(ApiException('SAVE_FAILED', err)),
          },
        Err(:final error) => Err(error),
      },
      success: (f) => 'Đã tải $f',
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Import vật liệu', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text('Excel (.xlsx), CSV hoặc PDF có chữ (chưa đọc được PDF scan). Tối đa 300 dòng / 10 trang.',
                style: TextStyle(color: Theme.of(context).colorScheme.outline, fontSize: 13)),
            const SizedBox(height: 14),
            _OptionCard(
              key: const Key('import-template'),
              icon: Icons.table_view_outlined,
              color: const Color(0xFF0F766E),
              title: 'Tài liệu theo mẫu',
              body: 'File đúng tiêu đề cột của file mẫu. Sai định dạng thì báo lỗi theo dòng / cột, không nhập gì.',
              onTap: () => _template(context),
              trailing: TextButton.icon(
                onPressed: () => _downloadTemplate(context),
                icon: const Icon(Icons.download, size: 18),
                label: const Text('Tải file mẫu'),
              ),
            ),
            const SizedBox(height: 10),
            _OptionCard(
              key: const Key('import-ai'),
              icon: Icons.auto_awesome,
              color: ColorName.primary,
              title: 'Nhập qua AI',
              body: 'Hỏi về vật liệu hoặc tải nhiều bảng giá. AI hỏi lại chỗ thiếu để bạn kiểm tra trước khi nhập.',
              onTap: () => _ai(context),
            ),
          ]),
        ),
      );
}

class _OptionCard extends StatelessWidget {
  const _OptionCard({super.key, required this.icon, required this.color, required this.title, required this.body, required this.onTap, this.trailing});
  final IconData icon;
  final Color color;
  final String title;
  final String body;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Material(
        color: color.withValues(alpha: 0.06),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: color.withValues(alpha: 0.25))),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CircleAvatar(radius: 22, backgroundColor: color, child: Icon(icon, color: Colors.white)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5, color: color)),
                  const SizedBox(height: 3),
                  Text(body, style: const TextStyle(fontSize: 13, height: 1.35)),
                  ?trailing,
                ]),
              ),
              Icon(Icons.chevron_right, color: color),
            ]),
          ),
        ),
      );
}

/// File theo mẫu sai định dạng: liệt kê lỗi theo dòng / cột.
class TemplateErrorsDialog extends StatelessWidget {
  const TemplateErrorsDialog({super.key, required this.session});
  final ImportSession session;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      icon: Icon(Icons.error_outline, color: scheme.error),
      title: const Text('File chưa đúng định dạng'),
      content: SizedBox(
        width: 520,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${session.filename}: ${session.errors.length} lỗi. Chưa nhập dòng nào. Sửa file rồi tải lại.'),
          const SizedBox(height: 10),
          Flexible(
            child: ListView(shrinkWrap: true, children: [
              for (final e in session.errors)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(color: scheme.errorContainer, borderRadius: BorderRadius.circular(8)),
                    child: Text(e.row == null ? 'File' : 'Dòng ${e.row}', style: TextStyle(color: scheme.onErrorContainer, fontWeight: FontWeight.w600, fontSize: 12)),
                  ),
                  title: Text(e.column == null ? e.message : '${e.column}: ${e.message}'),
                ),
            ]),
          ),
        ]),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Đã hiểu'))],
    );
  }
}
