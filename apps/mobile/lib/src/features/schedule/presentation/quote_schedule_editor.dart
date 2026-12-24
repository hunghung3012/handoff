import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../common/common.dart';
import '../domain/schedule.dart';
import 'quote_schedule_draft.dart';
import 'free_task_sheet.dart';

/// F1 [7]: chỉ thợ sửa nháp thấy các điều khiển tính thử ngày thi công.
class QuoteScheduleEditor extends StatefulWidget {
  const QuoteScheduleEditor({super.key, required this.draft, required this.onUseEnd});

  final QuoteScheduleDraft draft;
  final ValueChanged<String> onUseEnd;

  @override
  State<QuoteScheduleEditor> createState() => _QuoteScheduleEditorState();
}

class _QuoteScheduleEditorState extends State<QuoteScheduleEditor> {
  static const _limit = 3;
  bool _expanded = false;
  QuoteScheduleDraft get draft => widget.draft;

  Future<void> _add() async {
    FocusScope.of(context).unfocus();
    final result = await AppBottomSheet.show<({FreeTask task, String? after})>(
      context,
      builder: (_) => FreeTaskSheet(tasks: draft.tasks.toList()),
    );
    if (!mounted || result == null || !draft.canAdd || !draft.ready) return;
    draft.insert(result.task, result.after);
    setState(() => _expanded = true);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: draft,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Row(
          children: [
            const AppText('Số thợ', fontSize: 13),
            const SizedBox(width: 8),
            Expanded(
              child: AppTextField(
                key: const Key('schedule-workers'),
                hintText: '1–100',
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                controller: draft.workers,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                maxLength: 3,
                borderRadius: BorderRadius.circular(12),
                onChanged: (_) => draft.changed(),
              ),
            ),
            const SizedBox(width: 14),
            const Flexible(child: AppText('Làm cả Chủ nhật', fontSize: 13)),
            Switch(
              key: const Key('schedule-sunday'),
              value: draft.workSunday,
              activeThumbColor: ColorName.primary,
              onChanged: draft.toggleSunday,
            ),
          ],
        ),
        if (draft.invalidWorkers) const AppText('Nhập từ 1 đến 100 thợ để tính ngày.', fontSize: 12),
        if (draft.ready) ...[
          const SizedBox(height: 8),
          if (draft.loading) const LinearProgressIndicator(minHeight: 2, color: ColorName.primary),
          if (draft.adjusted)
            const AppText(
              'Dự toán đã đổi, app đã cập nhật danh sách việc',
              textAlign: TextAlign.left,
              textColor: ColorName.primary,
              fontSize: 13,
            ),
          if (draft.error case final message?)
            Row(
              children: [
                Expanded(child: AppText(message, fontSize: 13, textAlign: TextAlign.left)),
                TextButton(onPressed: draft.retry, child: const Text('Thử lại')),
              ],
            ),
          if (draft.tasks.isNotEmpty || draft.endDate != null) ...[
            _list(),
            if (draft.tasks.length > _limit)
              Center(
                child: TextButton(
                  onPressed: () => setState(() => _expanded = !_expanded),
                  child: Text(_expanded ? 'Thu gọn' : 'Xem tất cả (${draft.tasks.length} việc)'),
                ),
              ),
            if (draft.canAdd)
              AppButton(
                key: const Key('schedule-add'),
                title: 'Thêm việc',
                buttonType: ButtonType.outline,
                height: 40,
                onPressed: _add,
              ),
          ],
          if (draft.endDate case final date?)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                AppText('Dự kiến xong: ${DateTime.parse(date).localized}', fontSize: 13, fontWeight: FontWeight.w600),
                TextButton(onPressed: () => widget.onUseEnd(date), child: const Text('Dùng ngày này')),
              ],
            ),
        ],
      ],
    ),
  );

  Widget _list() {
    final long = draft.tasks.length > _limit;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: _expanded && long ? MediaQuery.sizeOf(context).height * .55 : double.infinity,
      ),
      child: ReorderableListView.builder(
        primary: false,
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        physics: _expanded && long ? const ClampingScrollPhysics() : const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        itemCount: !_expanded && long ? _limit : draft.tasks.length,
        onReorder: draft.reorder,
        itemBuilder: (_, index) => _row(draft.tasks[index], index),
      ),
    );
  }

  Widget _row(ScheduleTask task, int index) {
    final days = draft.daysFor(task);
    final labor = task.laborCong?.replaceAll('.', ',');
    final detail = task.dayKind == 'wait'
        ? 'Chờ (tính cả ngày nghỉ)'
        : labor == null || task.basis == 'default'
        ? 'ước lượng'
        : '$labor công, ${task.workers} thợ';
    return Container(
      key: ValueKey(task.ref),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: ColorName.grayE8)),
      ),
      child: Row(
        children: [
          ReorderableDragStartListener(
            index: index,
            child: const SizedBox(width: 36, height: 44, child: Icon(Icons.drag_handle, color: ColorName.gray77)),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppText(task.name, textAlign: TextAlign.left, fontSize: 13, fontWeight: FontWeight.w500),
                AppText(detail, fontSize: 12, textAlign: TextAlign.left, textColor: ColorName.gray77),
              ],
            ),
          ),
          _icon(Icons.remove, 'Giảm ngày', days > 1 ? () => draft.changeDays(task, -1) : null),
          AppText('$days ngày', fontSize: 12),
          _icon(Icons.add, 'Tăng ngày', days < 3650 ? () => draft.changeDays(task, 1) : null),
          if (task.kind == 'free') _icon(Icons.delete_outline, 'Xoá việc', () => draft.remove(task.ref)),
        ],
      ),
    );
  }

  Widget _icon(IconData icon, String label, VoidCallback? action) => IconButton(
    tooltip: label,
    onPressed: action,
    color: ColorName.primary,
    icon: Icon(icon, size: 19),
    constraints: const BoxConstraints(minWidth: 36, minHeight: 44),
    padding: EdgeInsets.zero,
  );
}
