import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../common/common.dart';
import '../../domain/assistant.dart';

/// C5 [4]: biểu mẫu chip chọn 1 / nhiều, chip "Khác…" và nút "Gửi trả lời" cho câu hỏi gợi ý nhanh.
/// Riêng `confirm_brief` và `image` giữ hành vi bấm gửi ngay.
class InquiryAnswerForm extends StatefulWidget {
  const InquiryAnswerForm({super.key, required this.questions, required this.onAnswer});

  final List<Question> questions;
  final ValueChanged<String> onAnswer;

  @override
  State<InquiryAnswerForm> createState() => _InquiryAnswerFormState();
}

class _InquiryAnswerFormState extends State<InquiryAnswerForm> {
  final Map<String, Set<String>> _selected = {};
  final Map<String, bool> _otherOpen = {};
  final Map<String, TextEditingController> _otherCtrls = {};

  bool _isInstant(Question q) => q.id == 'confirm_brief' || q.id == 'image';

  TextEditingController _otherCtrl(String qid) => _otherCtrls.putIfAbsent(qid, TextEditingController.new);

  @override
  void didUpdateWidget(covariant InquiryAnswerForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.questions != widget.questions) {
      final validIds = {for (final q in widget.questions) q.id};
      _selected.removeWhere((k, _) => !validIds.contains(k));
      _otherOpen.removeWhere((k, _) => !validIds.contains(k));
    }
  }

  @override
  void dispose() {
    for (final c in _otherCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _toggleOption(Question q, String option) {
    setState(() {
      final set = _selected.putIfAbsent(q.id, () => <String>{});
      if (q.multi) {
        if (!set.add(option)) set.remove(option);
      } else {
        final wasSelected = set.contains(option);
        set.clear();
        if (!wasSelected) set.add(option);
        _otherOpen[q.id] = false;
      }
    });
  }

  void _toggleOther(Question q) {
    setState(() {
      final open = !(_otherOpen[q.id] ?? false);
      _otherOpen[q.id] = open;
      if (!q.multi && open) {
        _selected[q.id]?.clear();
      }
    });
  }

  List<String> _choicesFor(Question q) {
    final set = _selected[q.id] ?? const <String>{};
    final out = <String>[
      for (final o in q.options)
        if (set.contains(o)) o,
    ];
    if (_otherOpen[q.id] == true) {
      final custom = _otherCtrl(q.id).text.trim();
      if (custom.isNotEmpty) out.add(custom);
    }
    return out;
  }

  void _submit() {
    final lines = <String>[
      for (final q in widget.questions)
        if (!_isInstant(q))
          () {
            final choices = _choicesFor(q);
            return choices.isEmpty ? '${q.text} (chưa trả lời)' : '${q.text} ${choices.join(', ')}';
          }(),
    ];
    if (lines.isNotEmpty) widget.onAnswer(lines.join('\n'));
  }

  @override
  Widget build(BuildContext context) {
    final hasRegular = widget.questions.any((q) => !_isInstant(q));
    final hasAnySelection = widget.questions.any((q) => !_isInstant(q) && _choicesFor(q).isNotEmpty);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final q in widget.questions) ...[
          _QuestionLine(text: q.text),
          if (q.options.isNotEmpty || !_isInstant(q))
            Padding(
              padding: EdgeInsets.only(left: 14.w, bottom: 8.h),
              child: Wrap(
                spacing: 6.w,
                runSpacing: 6.h,
                children: [
                  if (_isInstant(q))
                    for (final o in q.options)
                      AnswerChip(key: Key('answer-${q.id}-$o'), label: o, onTap: () => widget.onAnswer(o))
                  else ...[
                    for (final o in q.options)
                      AnswerChip(
                        key: Key('answer-${q.id}-$o'),
                        label: o,
                        selected: _selected[q.id]?.contains(o) ?? false,
                        onTap: () => _toggleOption(q, o),
                      ),
                    AnswerChip(
                      key: Key('answer-${q.id}-other'),
                      label: 'Khác…',
                      selected: _otherOpen[q.id] == true,
                      onTap: () => _toggleOther(q),
                    ),
                  ],
                ],
              ),
            ),
          if (!_isInstant(q) && _otherOpen[q.id] == true)
            Padding(
              padding: EdgeInsets.only(left: 14.w, bottom: 8.h),
              child: TextField(
                key: Key('answer-${q.id}-other-input'),
                controller: _otherCtrl(q.id),
                maxLines: 1,
                onChanged: (_) => setState(() {}),
                style: TextStyle(fontSize: 13.5.sp, color: ColorName.black07, fontFamily: FontFamily.roboto),
                decoration: InputDecoration(
                  hintText: 'Nhập lựa chọn khác…',
                  hintStyle: TextStyle(fontSize: 13.5.sp, color: ColorName.grayAA),
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12.r),
                    borderSide: const BorderSide(color: ColorName.grayCC),
                  ),
                ),
              ),
            ),
        ],
        if (hasRegular)
          Padding(
            padding: EdgeInsets.only(left: 14.w, top: 4.h),
            child: AppButton(
              key: const Key('answer-submit'),
              title: 'Gửi trả lời',
              height: 40,
              isButtonDisabled: !hasAnySelection,
              onPressed: hasAnySelection ? _submit : null,
            ),
          ),
      ],
    );
  }
}

class _QuestionLine extends StatelessWidget {
  const _QuestionLine({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: 6.h),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          margin: EdgeInsets.only(top: 6.h),
          width: 6.w,
          height: 6.w,
          decoration: const BoxDecoration(color: ColorName.primary, shape: BoxShape.circle),
        ),
        SizedBox(width: 8.w),
        Expanded(
          child: AppText(text, textColor: ColorName.black07, textAlign: TextAlign.left, maxLines: null),
        ),
      ],
    ),
  );
}

/// C5 [4]: chip trả lời nhanh (dùng cho InquiryAnswerForm và ImageOfferContent).
class AnswerChip extends StatelessWidget {
  const AnswerChip({super.key, required this.label, required this.onTap, this.selected = false});

  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    behavior: HitTestBehavior.opaque,
    child: Container(
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
      decoration: BoxDecoration(
        color: selected ? ColorName.primary : ColorName.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(20.r),
        border: Border.all(color: selected ? ColorName.primary : ColorName.primary.withValues(alpha: 0.5)),
      ),
      child: AppText(
        label,
        fontSize: 13,
        fontWeight: FontWeight.w500,
        textColor: selected ? Colors.white : ColorName.primary,
      ),
    ),
  );
}
