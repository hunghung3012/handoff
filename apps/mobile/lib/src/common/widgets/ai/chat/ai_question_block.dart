import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../gen/colors.gen.dart';
import '../../app_text.dart';

/// C6 [4]: source_ref của câu hỏi, bảng tính từ 0 và dòng gốc tính từ 1.
typedef AiSourceRef = ({String fileId, int tableIndex, int row});

/// C6 [4]: mức độ cần kiểm tra của dòng nguồn.
enum AiSeverity { info, warning, error }

/// C6 [4]: một câu trong bong bóng AI. Màn giữ [selected] (kể cả đáp án tự nhập),
/// mở composer qua [onOther] và bỏ các callback chọn đáp án cho tin cũ.
class AiQuestionBlock extends StatelessWidget {
  const AiQuestionBlock({
    super.key,
    required this.text,
    this.options = const [],
    this.multi = false,
    this.selected = const {},
    this.onChanged,
    this.onOther,
    this.otherActive = false,
    this.sourceRef,
    this.onSourceTap,
    this.severity,
  });

  final String text;
  final List<String> options;
  final bool multi;
  final Set<String> selected;
  final ValueChanged<Set<String>>? onChanged;
  final VoidCallback? onOther;
  final bool otherActive;
  final AiSourceRef? sourceRef;
  final ValueChanged<AiSourceRef>? onSourceTap;
  final AiSeverity? severity;

  void _toggle(String option) {
    final next = multi ? {...selected} : <String>{};
    if (selected.contains(option)) {
      next.remove(option);
    } else {
      next.add(option);
    }
    onChanged?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final ref = sourceRef;
    final linked = ref != null && onSourceTap != null;
    final color = switch (severity) {
      AiSeverity.error => Theme.of(context).colorScheme.error,
      AiSeverity.warning => Colors.orange.shade900,
      AiSeverity.info => ColorName.primary,
      null => linked ? ColorName.primary : ColorName.black07,
    };
    final custom = selected.where((value) => !options.contains(value)).firstOrNull;
    final title = AppText(
      text,
      textAlign: TextAlign.left,
      fontSize: 14,
      height: 1.35,
      fontWeight: FontWeight.w600,
      textColor: color,
      decoration: linked ? TextDecoration.underline : null,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6.h,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              selected.isNotEmpty ? Icons.check_circle : Icons.help_outline,
              size: 17.sp,
              color: severity == null ? ColorName.primary : color,
            ),
            SizedBox(width: 6.w),
            Expanded(
              child: linked
                  ? Semantics(
                      link: true,
                      child: InkWell(onTap: () => onSourceTap!(ref), child: title),
                    )
                  : title,
            ),
          ],
        ),
        if ((onChanged != null && options.isNotEmpty) || onOther != null)
          Wrap(
            spacing: 6.w,
            runSpacing: 4.h,
            children: [
              if (onChanged != null)
                for (final option in options) _chip(option, selected.contains(option), () => _toggle(option)),
              if (onOther != null) _chip(custom ?? 'Khác…', otherActive || custom != null, onOther!, edit: true),
            ],
          ),
      ],
    );
  }

  Widget _chip(String label, bool picked, VoidCallback onTap, {bool edit = false}) {
    final color = picked ? ColorName.white : ColorName.black33;
    return FilterChip(
      label: AppText(label, fontSize: 13, height: 1.25, textColor: color, textAlign: TextAlign.left),
      avatar: edit ? Icon(Icons.edit_outlined, color: color, size: 15.sp) : null,
      selected: picked,
      showCheckmark: multi && !edit,
      checkmarkColor: ColorName.white,
      selectedColor: ColorName.primary,
      backgroundColor: ColorName.white,
      side: BorderSide(color: picked ? ColorName.primary : ColorName.grayE8),
      shape: const StadiumBorder(),
      visualDensity: VisualDensity.compact,
      onSelected: (_) => onTap(),
    );
  }
}
