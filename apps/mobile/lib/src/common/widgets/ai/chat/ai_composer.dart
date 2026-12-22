import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../extension/theme_context_x.dart';
import '../../../gen/colors.gen.dart';
import '../../app_text.dart';

/// C6 [4]: một file trong dải đính kèm. [progress] từ 0 đến 1, null khi chưa biết tiến độ.
class AiAttachment extends StatelessWidget {
  const AiAttachment({super.key, required this.name, this.progress, this.preview, this.onRemove})
    : assert(progress == null || (progress >= 0 && progress <= 1));

  final String name;
  final double? progress;
  final Widget? preview;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => Container(
    width: 200.w,
    padding: EdgeInsets.only(left: 10.w, right: onRemove == null ? 10.w : 0),
    decoration: BoxDecoration(color: ColorName.grayF3, borderRadius: BorderRadius.circular(12.r)),
    child: Row(
      children: [
        SizedBox.square(
          dimension: 28.w,
          child: preview ?? Icon(Icons.description_outlined, color: ColorName.primary, size: 22.sp),
        ),
        SizedBox(width: 8.w),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Tooltip(
                message: name,
                child: AppText(name, fontSize: 13, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              SizedBox(height: 7.h),
              LinearProgressIndicator(
                value: progress,
                semanticsLabel: name,
                color: ColorName.primary,
                backgroundColor: ColorName.grayE8,
                borderRadius: BorderRadius.circular(4.r),
              ),
            ],
          ),
        ),
        if (onRemove != null)
          IconButton(
            tooltip: 'Bỏ $name',
            onPressed: onRemove,
            icon: Icon(Icons.close, size: 17.sp),
          ),
      ],
    ),
  );
}

/// C6 [4]: ô nhập dùng chung. Màn giữ controller và focusNode, chuyển [onSend] sang
/// lưu đáp án khi có [answering] và tự dọn hoặc khôi phục bản nháp sau khi xử lý.
/// Chỉ khi trả lời mới cho xác nhận chuỗi rỗng để bỏ đáp án tự nhập.
class AiComposer extends StatelessWidget {
  const AiComposer({
    super.key,
    required this.controller,
    required this.onSend,
    this.focusNode,
    this.enabled = true,
    this.hintText = 'Nhắn tin…',
    this.leading,
    this.trailing,
    this.onAttach,
    this.attachments = const [],
    this.answering,
    this.onCancelAnswer,
    this.header,
  }) : assert(answering == null || onCancelAnswer != null);

  final TextEditingController controller;
  final FocusNode? focusNode;
  final ValueChanged<String> onSend;
  final bool enabled;
  final String hintText;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onAttach;
  final List<AiAttachment> attachments;
  final String? answering;
  final VoidCallback? onCancelAnswer;

  /// C6 [6]: dòng phụ trên cùng (vd. 📍 địa chỉ công trình của chat dự toán).
  final Widget? header;

  bool get _canSubmit => enabled && (answering != null || controller.text.trim().isNotEmpty);

  void _submit() {
    if (_canSubmit) onSend(controller.text.trim());
  }

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: ColorName.whiteEE)),
    ),
    padding: EdgeInsets.symmetric(vertical: 8.h, horizontal: 12.w),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 8.h,
      children: [
        ?header,
        if (attachments.isNotEmpty)
          SizedBox(
            height: 56.w,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: attachments.length,
              separatorBuilder: (_, _) => SizedBox(width: 8.w),
              itemBuilder: (_, i) => attachments[i],
            ),
          ),
        if (answering != null)
          Container(
            key: const Key('ai-answering'),
            padding: EdgeInsets.only(left: 12.w),
            decoration: BoxDecoration(
              color: ColorName.primary.withValues(alpha: 0.09),
              borderRadius: BorderRadius.circular(12.r),
            ),
            child: Row(
              children: [
                Icon(Icons.subdirectory_arrow_right, size: 18.sp, color: ColorName.primary),
                SizedBox(width: 6.w),
                Expanded(
                  child: AppText(
                    'Trả lời: $answering',
                    textAlign: TextAlign.left,
                    fontSize: 13,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  key: const Key('ai-answering-cancel'),
                  tooltip: 'Huỷ',
                  visualDensity: VisualDensity.compact,
                  onPressed: onCancelAnswer,
                  icon: Icon(Icons.close, size: 18.sp),
                ),
              ],
            ),
          ),
        Container(
          padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 4.h),
          decoration: BoxDecoration(
            color: ColorName.grayF3,
            borderRadius: BorderRadius.circular(28.r),
            border: Border.all(color: ColorName.whiteEE),
          ),
          child: Row(
            children: [
              ?leading,
              if (onAttach != null)
                IconButton(
                  tooltip: 'Đính kèm',
                  onPressed: enabled ? onAttach : null,
                  icon: Icon(Icons.attach_file_rounded, size: 21.sp, color: ColorName.gray55),
                ),
              Expanded(
                child: TextField(
                  key: const Key('ai-input'),
                  controller: controller,
                  focusNode: focusNode,
                  enabled: enabled,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _submit(),
                  style: context.textTheme.regular.copyWith(fontSize: 14.sp, color: ColorName.black07),
                  decoration: InputDecoration(
                    hintText: answering == null ? hintText : 'Gõ câu trả lời…',
                    hintStyle: TextStyle(fontSize: 14.sp, color: ColorName.gray77),
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 10.h),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                  ),
                ),
              ),
              ?trailing,
              ValueListenableBuilder(
                valueListenable: controller,
                builder: (_, _, _) => IconButton.filled(
                  key: const Key('ai-send'),
                  tooltip: answering == null ? 'Gửi' : 'Xong',
                  style: IconButton.styleFrom(
                    backgroundColor: ColorName.primary,
                    foregroundColor: ColorName.white,
                    disabledBackgroundColor: ColorName.grayE8,
                    disabledForegroundColor: ColorName.gray99,
                  ),
                  onPressed: _canSubmit ? _submit : null,
                  icon: Icon(answering == null ? Icons.arrow_upward_rounded : Icons.check_rounded, size: 20.sp),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
