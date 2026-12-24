import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../common/common.dart';
import '../domain/schedule.dart';

/// F1 [7]: việc ngoài dự toán chỉ thay đổi thời gian dự kiến.
class FreeTaskSheet extends StatefulWidget {
  const FreeTaskSheet({super.key, required this.tasks});

  final List<ScheduleTask> tasks;

  @override
  State<FreeTaskSheet> createState() => _FreeTaskSheetState();
}

class _FreeTaskSheetState extends State<FreeTaskSheet> {
  final _name = TextEditingController();
  final _days = TextEditingController(text: '1');
  String _kind = 'work';
  late String _after = widget.tasks.lastOrNull?.ref ?? '';
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _days.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    final days = int.tryParse(_days.text);
    if (name.isEmpty || name.length > 300) {
      setState(() => _error = 'Nhập tên việc từ 1 đến 300 ký tự.');
      return;
    }
    if (days == null || days < 1 || days > 3650) {
      setState(() => _error = 'Nhập số ngày từ 1 đến 3650.');
      return;
    }
    final task = FreeTask(id: DateTime.now().microsecondsSinceEpoch.toString(), name: name, days: days, kind: _kind);
    Navigator.pop(context, (task: task, after: _after.isEmpty ? null : _after));
  }

  @override
  Widget build(BuildContext context) => AppBottomSheet(
    title: 'Thêm việc',
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AppText('Việc có tính tiền thì thêm trong Dự toán.', fontSize: 12, textColor: ColorName.gray55),
          const SizedBox(height: 12),
          AppTextField(
            key: const Key('free-name'),
            controller: _name,
            hintText: 'Tên việc',
            maxLength: 300,
            borderRadius: BorderRadius.circular(12),
          ),
          const SizedBox(height: 12),
          const AppText('Số ngày', fontSize: 13),
          AppTextField(
            key: const Key('free-days'),
            controller: _days,
            maxLength: 4,
            borderRadius: BorderRadius.circular(12),
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          ),
          _choice('Kiểu', _kind, const {'work': 'Việc làm', 'wait': 'Chờ (tính cả ngày nghỉ)'}, (v) => _kind = v),
          _choice('Chèn sau', _after, {
            '': 'Đầu danh sách',
            for (final (i, task) in widget.tasks.indexed) task.ref: '${i + 1}. ${task.name}',
          }, (v) => _after = v),
          if (_error != null) AppText(_error, fontSize: 13, textColor: Theme.of(context).colorScheme.error),
          const SizedBox(height: 16),
          AppButton(key: const Key('free-submit'), title: 'Thêm việc', onPressed: _submit),
        ],
      ),
    ),
  );

  Widget _choice(String label, String value, Map<String, String> choices, ValueChanged<String> select) =>
      DropdownButtonFormField<String>(
        decoration: InputDecoration(labelText: label),
        initialValue: value,
        isExpanded: true,
        items: [
          for (final e in choices.entries)
            DropdownMenuItem(
              value: e.key,
              child: Text(e.value, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) {
          if (v != null) select(v);
        },
      );
}
