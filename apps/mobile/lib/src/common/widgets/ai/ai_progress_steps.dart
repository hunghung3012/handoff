import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../app_text.dart';

/// C5 [5]: 1 bước AI đang làm ("Đang tra Gạch lát nền" · 12 mẫu).
@immutable
class AiStep {
  const AiStep({required this.key, required this.text, this.done = false, this.detail});
  final String key;
  final String text;
  final bool done;
  final String? detail;

  AiStep copyWith({bool? done, String? text, String? detail}) =>
      AiStep(key: key, text: text ?? this.text, done: done ?? this.done, detail: detail ?? this.detail);

  @override
  bool operator ==(Object other) =>
      other is AiStep && other.key == key && other.text == text && other.done == done && other.detail == detail;

  @override
  int get hashCode => Object.hash(key, text, done, detail);
}

/// C5 [5]: danh sách bước nối dần: đang chạy = vòng xoay, xong = ✓ màu primary; chỉ hiện [maxVisible] bước gần nhất,
/// bước cũ hơn gom thành "+N bước". Dòng mới trượt vào (AnimatedSize + fade 200 ms).
class AiProgressSteps extends StatelessWidget {
  const AiProgressSteps({super.key, required this.steps, this.maxVisible = 4});
  final List<AiStep> steps;
  final int maxVisible;

  @override
  Widget build(BuildContext context) {
    final hidden = steps.length > maxVisible ? steps.length - maxVisible : 0;
    final scheme = Theme.of(context).colorScheme;
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      alignment: Alignment.topLeft,
      child: Column(
        key: const Key('ai-steps'),
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hidden > 0)
            SizedBox(
              height: 22.h,
              child: AppText('+$hidden bước', fontSize: 12, textColor: scheme.outline, textAlign: TextAlign.left),
            ),
          for (final s in steps.skip(hidden)) _StepRow(key: ValueKey('ai-step-${s.key}'), step: s),
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({super.key, required this.step});
  final AiStep step;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 200),
      builder: (_, v, child) => Opacity(opacity: v, child: child),
      child: SizedBox(
        height: 22.h,
        child: Row(
          children: [
            SizedBox.square(
              dimension: 14.sp,
              child: step.done
                  ? Icon(Icons.check_circle, size: 14.sp, color: scheme.primary, semanticLabel: 'xong')
                  : Padding(
                      padding: EdgeInsets.all(1.5.sp),
                      child: CircularProgressIndicator(strokeWidth: 1.6, color: scheme.primary),
                    ),
            ),
            SizedBox(width: 8.w),
            Flexible(
              child: AppText(
                step.done ? step.text : '${step.text}…',
                fontSize: 13,
                textColor: scheme.onSurfaceVariant,
                textAlign: TextAlign.left,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (step.detail case final d?) ...[
              SizedBox(width: 8.w),
              AppText(d, fontSize: 12, textColor: scheme.outline),
            ],
          ],
        ),
      ),
    );
  }
}
