part of '../projects_screen.dart';

/// Sheet trạng thái (chép từ app cũ): danh sách trạng thái có chấm màu, ✓ ở trạng thái hiện tại.
/// Khác app cũ: 8 trạng thái cố định theo nghiệp vụ, không thêm / sửa / xoá; chỉ bấm được bước thợ tự làm
/// (huỷ khi chưa ký, đóng khi đang bảo hành), bước khác hiện "tự chuyển khi …". Trả về trạng thái được chọn.
class StatusBottomSheet extends StatelessWidget {
  const StatusBottomSheet({super.key, required this.current, this.canChange = true});

  final ProjectStatus current;
  final bool canChange;

  static Future<ProjectStatus?> show(BuildContext context, {required ProjectStatus current, bool canChange = true}) =>
      AppBottomSheet.show<ProjectStatus>(
        context,
        builder: (_) => StatusBottomSheet(current: current, canChange: canChange),
      );

  @override
  Widget build(BuildContext context) => AppBottomSheet(
    title: 'Trạng thái',
    // 8 dòng cố định: dựng hết (không lazy) để cuộn tới dòng nào cũng có.
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, st) in ProjectStatus.values.indexed) ...[
            if (i > 0) Divider(height: 1, color: ColorName.grayF3, indent: 56.w),
            _row(context, st),
          ],
        ],
      ),
    ),
  );

  Widget _row(BuildContext context, ProjectStatus st) {
    final isSelected = st == current;
    final manual = canChange && current.manualActionTo(st) != null;
    return InkWell(
      key: Key('status-${st.code}'),
      onTap: () {
        if (manual) {
          Navigator.pop(context, st);
        } else if (!isSelected) {
          context.toast(canChange ? st.howTo : 'Trạng thái do thợ và nghiệp vụ dự án quyết định.');
        }
      },
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 14.h),
        child: Row(
          children: [
            Icon(Icons.radio_button_unchecked, color: st.color, size: 24.w),
            SizedBox(width: 16.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppText(
                    st.label,
                    fontSize: 16,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                    textColor: isSelected || manual ? ColorName.black33 : ColorName.gray77,
                    textAlign: TextAlign.left,
                  ),
                  SizedBox(height: 4.h),
                  AppText(st.howTo, fontSize: 12, textColor: ColorName.gray99, textAlign: TextAlign.left, maxLines: 2),
                ],
              ),
            ),
            if (isSelected) Icon(Icons.check, color: Colors.green, size: 20.w),
            if (manual) Icon(Icons.chevron_right_rounded, color: ColorName.primary, size: 22.w),
          ],
        ),
      ),
    );
  }
}
