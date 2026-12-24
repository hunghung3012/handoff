import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../common/common.dart';
import '../domain/schedule.dart';
import '../domain/schedule_geometry.dart';
import '../domain/schedule_shift.dart';

/// F1 [9]: cùng ô nhập đội thợ cho báo giá và lịch nháp.
class ScheduleTeamFields extends StatelessWidget {
  const ScheduleTeamFields({
    super.key,
    required this.workers,
    required this.sunday,
    required this.onChanged,
    required this.onSunday,
  });
  final TextEditingController workers;
  final bool sunday;
  final VoidCallback onChanged;
  final ValueChanged<bool> onSunday;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      const AppText('Số thợ', fontSize: 13, textAlign: TextAlign.left),
      const SizedBox(width: 8),
      Expanded(
        child: AppTextField(
          key: const Key('schedule-workers'),
          hintText: '1–100',
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          controller: workers,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          maxLength: 3,
          borderRadius: BorderRadius.circular(12),
          onChanged: (_) => onChanged(),
        ),
      ),
      const SizedBox(width: 14),
      const Flexible(child: AppText('Làm cả Chủ nhật', fontSize: 13, textAlign: TextAlign.left)),
      Switch(
        key: const Key('schedule-sunday'),
        value: sunday,
        activeThumbColor: Colors.white,
        activeTrackColor: ColorName.primary,
        inactiveThumbColor: Colors.white,
        inactiveTrackColor: ColorName.grayAA,
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        onChanged: onSunday,
      ),
    ],
  );
}

const taskKinds = {'work': 'Việc làm', 'wait': 'Chờ (tính cả ngày nghỉ)'};

/// F1 [10]: ô chọn cùng viền, bo góc với AppTextField.
class ScheduleChoice extends StatelessWidget {
  const ScheduleChoice({
    super.key,
    required this.label,
    required this.value,
    required this.choices,
    required this.onChanged,
  });
  final String label, value;
  final Map<String, String> choices;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: ColorName.grayE8),
    );
    return DropdownButtonFormField<String>(
      decoration: InputDecoration(labelText: label, border: border, enabledBorder: border),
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
        if (v != null) onChanged(v);
      },
    );
  }
}

/// F1 [9]: hỏi trước khi bỏ chỉnh sửa hoặc xoá việc.
Future<bool> confirmSchedule(BuildContext context, String title, String submit, {String? content}) async {
  var ok = false;
  await showDialog<void>(
    context: context,
    builder: (_) =>
        AppCupertinoAlertDialog(title: title, content: content, submitButtonTitle: submit, onSubmit: () => ok = true),
  );
  return ok;
}

/// F1 [9]: dùng ngày dân sự, không chuyển múi giờ khi trả kết quả từ bộ chọn.
class ScheduleDateField extends StatelessWidget {
  const ScheduleDateField({super.key, required this.label, required this.date, required this.onChange});
  final String label;
  final DateTime? date;
  final ValueChanged<DateTime> onChange;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () async {
      final d = await showDatePicker(
        context: context,
        initialDate: date ?? ScheduleGeometry.vietnamDay(DateTime.now()),
        firstDate: DateTime(1),
        lastDate: DateTime(9999, 12, 31),
        helpText: label,
      );
      if (d != null && context.mounted) onChange(ScheduleGeometry.date(d));
    },
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: ColorName.grayF3, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppText(label, fontSize: 12, textColor: ColorName.gray55, textAlign: TextAlign.left),
          const SizedBox(height: 5),
          Row(
            children: [
              const Icon(Icons.calendar_today_outlined, size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: AppText(
                  date == null ? 'Chọn ngày' : ScheduleGeometry.label(date!),
                  maxLines: 1,
                  enableAutoResize: true,
                  textAlign: TextAlign.left,
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

typedef TaskInput = ({DateTime first, DateTime last, int workers, String name, String dayKind});

/// F1 [9]: sửa mốc ngày của một thanh hoặc nhập thời lượng cho việc mới.
class TaskForm extends StatefulWidget {
  const TaskForm({super.key, this.task, this.changeOrder, required this.workers, required this.sunday});
  final ScheduleTask? task;
  final Map<String, dynamic>? changeOrder;
  final int workers;
  final bool sunday;

  Future<TaskInput?> show(BuildContext context) => AppBottomSheet.show<TaskInput>(context, builder: (_) => this);

  @override
  State<TaskForm> createState() => _TaskFormState();
}

class _TaskFormState extends State<TaskForm> {
  late DateTime first = widget.task?.firstDay ?? ScheduleGeometry.vietnamDay(DateTime.now());
  late DateTime last = widget.task?.lastDay ?? first;
  late final workers = TextEditingController(text: '${widget.workers}');
  final days = TextEditingController(text: '1');
  final name = TextEditingController();
  late String kind = widget.task?.dayKind ?? 'work';
  String? error;
  bool get adding => widget.task == null;
  bool get free => adding && widget.changeOrder == null;

  @override
  void dispose() {
    workers.dispose();
    days.dispose();
    name.dispose();
    super.dispose();
  }

  void submit() {
    final n = int.tryParse(workers.text) ?? 0;
    final count = int.tryParse(days.text) ?? 0;
    if (free && (name.text.trim().isEmpty || name.text.trim().length > 300)) {
      setState(() => error = 'Nhập tên việc từ 1 đến 300 ký tự.');
      return;
    }
    if (n < 1 || n > 100 || count < 1 || count > 3650) {
      setState(() => error = 'Số thợ từ 1 đến 100, số ngày từ 1 đến 3650.');
      return;
    }
    if (adding) {
      final all = widget.sunday || kind == 'wait';
      try {
        first = advanceWork(first, 0, all);
        last = advanceWork(first, count - 1, all);
      } on ArgumentError {
        setState(() => error = 'Ngày kết thúc vượt phạm vi lịch.');
        return;
      }
    }
    if (first.isAfter(last)) {
      setState(() => error = 'Kết thúc phải từ ngày bắt đầu.');
      return;
    }
    Navigator.pop(context, (first: first, last: last, workers: n, name: name.text.trim(), dayKind: kind));
  }

  Widget number(String title, TextEditingController c) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppText(title, textAlign: TextAlign.left, padding: const EdgeInsets.symmetric(vertical: 6)),
      AppTextField(
        key: Key('task-$title'),
        controller: c,
        keyboardType: TextInputType.number,
        borderRadius: BorderRadius.circular(12),
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        maxLength: 4,
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => AppBottomSheet(
    title: !adding
        ? 'Sửa ngày'
        : free
        ? 'Thêm việc'
        : 'Thêm vào lịch',
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (free) ...[
            AppTextField(
              key: const Key('task-name'),
              controller: name,
              hintText: 'Tên việc',
              maxLength: 300,
              borderRadius: BorderRadius.circular(12),
            ),
            const SizedBox(height: 12),
            ScheduleChoice(label: 'Kiểu', value: kind, choices: taskKinds, onChanged: (v) => setState(() => kind = v)),
          ] else
            AppText(
              widget.task?.name ?? widget.changeOrder?['title'] ?? widget.changeOrder?['reason'],
              fontWeight: FontWeight.bold,
              textAlign: TextAlign.left,
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ScheduleDateField(
                  key: const Key('task-start'),
                  label: 'Bắt đầu',
                  date: first,
                  onChange: (v) => setState(() => first = v),
                ),
              ),
              if (!adding) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: ScheduleDateField(
                    key: const Key('task-end'),
                    label: 'Kết thúc',
                    date: last,
                    onChange: (v) => setState(() => last = v),
                  ),
                ),
              ],
            ],
          ),
          if (adding) number('Số ngày', days),
          number('Số thợ', workers),
          if (error != null) AppText(error, textColor: Theme.of(context).colorScheme.error, textAlign: TextAlign.left),
          const SizedBox(height: 14),
          AppButton(key: const Key('task-submit'), title: adding ? 'Thêm vào lịch' : 'Áp dụng', onPressed: submit),
        ],
      ),
    ),
  );
}
