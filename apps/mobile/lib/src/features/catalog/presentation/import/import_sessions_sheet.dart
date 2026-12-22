import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../common/common.dart';
import '../../../../core/result/result.dart';
import '../../data/catalog_repository.dart';
import '../../domain/material_import.dart';

/// C6 [7]: "3 giờ trước" / "22/12 14:05".
String importAgo(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'vừa xong';
  if (d.inHours < 1) return '${d.inMinutes} phút trước';
  if (d.inDays < 1) return '${d.inHours} giờ trước';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(t.day)}/${two(t.month)} ${two(t.hour)}:${two(t.minute)}';
}

/// C6 [7]: thẻ "Tiếp tục" phiên dở gần nhất (hiện cạnh panel tải khi đang ở phiên mới).
class ImportResumeCard extends StatelessWidget {
  const ImportResumeCard({super.key, required this.session, required this.onOpen});
  final ImportSessionSummary session;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('ai-resume'),
    margin: EdgeInsets.fromLTRB(12.w, 6.h, 12.w, 2.h),
    padding: EdgeInsets.fromLTRB(14.w, 10.h, 8.w, 10.h),
    decoration: BoxDecoration(
      color: ColorName.primary.withValues(alpha: .06),
      borderRadius: BorderRadius.circular(16.r),
      border: Border.all(color: ColorName.primary.withValues(alpha: .25)),
    ),
    child: Row(
      children: [
        Icon(Icons.history_rounded, color: ColorName.primary, size: 22.sp),
        SizedBox(width: 10.w),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2.h,
            children: [
              const AppText('Tiếp tục phiên nhập dở', fontSize: 13.5, fontWeight: FontWeight.w600, textAlign: TextAlign.left),
              AppText(
                '${session.title} · ${session.okCount}/${session.total} dòng · ${importAgo(session.updatedAt)}',
                fontSize: 12,
                textColor: ColorName.gray55,
                textAlign: TextAlign.left,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        TextButton(
          key: const Key('ai-resume-open'),
          onPressed: onOpen,
          child: const AppText('Mở', fontSize: 13.5, fontWeight: FontWeight.w600, textColor: ColorName.primary),
        ),
      ],
    ),
  );
}

/// C6 [7]: lịch sử phiên nhập qua AI: "Đang dở" (mở tiếp, xoá được) và "Đã nhập" (chỉ xem).
/// Trả về phiên người dùng chọn mở (hoặc null).
class ImportSessionsSheet extends StatefulWidget {
  const ImportSessionsSheet({super.key, required this.repo, this.currentId});
  final CatalogRepository repo;
  final String? currentId;

  static Future<ImportSessionSummary?> show(BuildContext context, CatalogRepository repo, {String? currentId}) =>
      showModalBottomSheet<ImportSessionSummary>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => ImportSessionsSheet(repo: repo, currentId: currentId),
      );

  @override
  State<ImportSessionsSheet> createState() => _ImportSessionsSheetState();
}

class _ImportSessionsSheetState extends State<ImportSessionsSheet> {
  List<ImportSessionSummary>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await widget.repo.aiImports();
    if (!mounted) return;
    setState(() {
      switch (r) {
        case Ok(:final value):
          _items = value;
        case Err(:final error):
          _error = error.message;
      }
    });
  }

  Future<void> _delete(ImportSessionSummary s) async {
    var ok = false;
    await showDialog<void>(
      context: context,
      builder: (_) => AppCupertinoAlertDialog(
        title: 'Xoá phiên nhập dở?',
        content: 'Xoá cuộc trò chuyện và tài liệu đã tải của phiên này. Không khôi phục được.',
        submitButtonTitle: 'Xoá',
        onSubmit: () => ok = true,
      ),
    );
    if (!ok || !mounted) return;
    final r = await widget.repo.deleteAiImport(s.id);
    if (!mounted) return;
    if (r case Err(:final error)) return context.toast(error.message);
    setState(() => _items = [for (final x in _items ?? const <ImportSessionSummary>[]) if (x.id != s.id) x]);
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final open = [for (final s in items ?? const <ImportSessionSummary>[]) if (!s.done) s];
    final done = [for (final s in items ?? const <ImportSessionSummary>[]) if (s.done) s];
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: 0.75.sh),
        child: items == null
            ? Padding(
                padding: EdgeInsets.all(24.w),
                child: _error != null ? AppText(_error, textColor: ColorName.gray77) : const Center(child: CircularProgressIndicator()),
              )
            : ListView(
                key: const Key('ai-sessions'),
                shrinkWrap: true,
                padding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 16.h),
                children: [
                  const AppText('Phiên nhập qua AI', fontSize: 17, fontWeight: FontWeight.w600, textAlign: TextAlign.left),
                  _Group(title: 'Đang dở', empty: 'Không có phiên nhập dở.'),
                  for (final s in open)
                    _Tile(
                      s: s,
                      current: s.id == widget.currentId,
                      onOpen: () => Navigator.pop(context, s),
                      onDelete: s.id == widget.currentId ? null : () => _delete(s),
                    ),
                  if (open.isEmpty) const _Empty('Không có phiên nhập dở.'),
                  _Group(title: 'Đã nhập', empty: ''),
                  for (final s in done) _Tile(s: s, current: s.id == widget.currentId, onOpen: () => Navigator.pop(context, s)),
                  if (done.isEmpty) const _Empty('Chưa có phiên nào đã nhập.'),
                ],
              ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.empty});
  final String title;
  final String empty;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: 14.h, bottom: 4.h),
    child: AppText(title, fontSize: 13, fontWeight: FontWeight.w600, textColor: ColorName.gray77, textAlign: TextAlign.left),
  );
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(vertical: 6.h),
    child: AppText(text, fontSize: 13, textColor: ColorName.gray99, textAlign: TextAlign.left),
  );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.s, required this.current, required this.onOpen, this.onDelete});
  final ImportSessionSummary s;
  final bool current;
  final VoidCallback onOpen;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) => ListTile(
    key: Key('ai-session-${s.id}'),
    contentPadding: EdgeInsets.zero,
    leading: Icon(s.done ? Icons.task_alt : Icons.pending_actions_outlined, color: s.done ? Colors.green : ColorName.primary),
    title: AppText(s.title, fontSize: 14, fontWeight: FontWeight.w500, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.left),
    subtitle: AppText(
      '${current ? 'Đang mở · ' : ''}${s.okCount}/${s.total} dòng · ${importAgo(s.updatedAt)}',
      fontSize: 12,
      textColor: ColorName.gray55,
      textAlign: TextAlign.left,
    ),
    trailing: onDelete == null
        ? null
        : IconButton(tooltip: 'Xoá phiên', icon: const Icon(Icons.delete_outline), onPressed: onDelete),
    onTap: current ? null : onOpen,
  );
}
