part of '../projects_screen.dart';

/// Chip lọc trạng thái (chép từ app cũ): viền xám, chọn thì viền + nền xanh nhạt; tên + số đếm.
class _FilterChip extends StatelessWidget {
  const _FilterChip({
    super.key,
    required this.label,
    required this.count,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque, // AppText bỏ qua chạm (IgnorePointer)
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
      decoration: BoxDecoration(
        color: isSelected ? ColorName.primary.withValues(alpha: 0.12) : Colors.transparent,
        borderRadius: BorderRadius.circular(20.r),
        border: Border.all(color: isSelected ? ColorName.primary : ColorName.grayCC, width: 1.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppText(
            label,
            fontSize: 13,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            textColor: isSelected ? ColorName.primary : ColorName.gray77,
          ),
          SizedBox(width: 4.w),
          AppText(
            '$count',
            fontSize: 13,
            fontWeight: FontWeight.w500,
            textColor: isSelected ? ColorName.primary : ColorName.gray99,
          ),
        ],
      ),
    ),
  );
}
