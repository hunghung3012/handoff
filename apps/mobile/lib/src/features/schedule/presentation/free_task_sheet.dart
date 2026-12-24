import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../common/common.dart';
import '../domain/schedule.dart';
import 'schedule_forms.dart';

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
          const AppText(
            'Việc có tính tiền thì thêm trong Dự toán.',
            fontSize: 12,
            textColor: ColorName.gray55,
            textAlign: TextAlign.left,
          ),
          const SizedBox(height: 12),
          AppTextField(
            key: const Key('free-name'),
            controller: _name,
            hintText: 'Tên việc',
            maxLength: 300,
            borderRadius: BorderRadius.circular(12),
          ),
          const SizedBox(height: 12),
          const AppText('Số ngày', fontSize: 13, textAlign: TextAlign.left),
          AppTextField(
            key: const Key('free-days'),
            controller: _days,
            maxLength: 4,
            borderRadius: BorderRadius.circular(12),
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          ),
          const SizedBox(height: 12),
          ScheduleChoice(label: 'Kiểu', value: _kind, choices: taskKinds, onChanged: (v) => _kind = v),
          const SizedBox(height: 12),
          ScheduleChoice(
            label: 'Chèn sau',
            value: _after,
            choices: {
              '': 'Đầu danh sách',
              for (final (i, task) in widget.tasks.indexed) task.ref: '${i + 1}. ${task.name}',
            },
            onChanged: (v) => _after = v,
          ),
          if (_error != null)
            AppText(_error, fontSize: 13, textColor: Theme.of(context).colorScheme.error, textAlign: TextAlign.left),
          const SizedBox(height: 16),
          AppButton(key: const Key('free-submit'), title: 'Thêm việc', onPressed: _submit),
        ],
      ),
    ),
  );
}
