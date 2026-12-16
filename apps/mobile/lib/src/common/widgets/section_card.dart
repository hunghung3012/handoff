import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../constants/ui_const.dart';
import '../gen/colors.gen.dart';
import 'app_text.dart';

/// Thẻ trắng bo 24 của màn chi tiết dự án app cũ (_SectionCard): tiêu đề đậm + nút chữ / widget bên phải.
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    required this.title,
    required this.child,
    this.actionLabel,
    this.onActionTap,
    this.trailing,
    this.onTap,
  });

  final String title;
  final Widget child;
  final String? actionLabel;
  final VoidCallback? onActionTap;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    behavior: HitTestBehavior.opaque,
    child: Container(
      width: double.infinity,
      padding: EdgeInsets.all(20.r),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24.r),
        border: Border.all(color: ColorName.grayE8.withValues(alpha: 0.8)),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 20, offset: const Offset(0, 8))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                flex: 3,
                child: AppText(
                  title,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  textColor: ColorName.black07,
                  textAlign: TextAlign.left,
                  maxLines: 2,
                ),
              ),
              // Bên phải (chip trạng thái, ⋮) co lại khi tên dài / chữ to, không tràn.
              if (trailing != null)
                Flexible(flex: 2, child: Align(alignment: Alignment.centerRight, child: trailing)),
              if (actionLabel != null)
                GestureDetector(
                  behavior: HitTestBehavior.opaque, // AppText bỏ qua chạm (IgnorePointer)
                  onTap: onActionTap,
                  child: AppText(actionLabel, fontSize: 16, fontWeight: FontWeight.w700, textColor: ColorName.gray77),
                ),
            ],
          ),
          SizedBox(height: 18.h),
          child,
        ],
      ),
    ),
  );
}

/// Dòng icon + chữ trong SectionCard (app cũ: _DetailRow).
class DetailRow extends StatelessWidget {
  const DetailRow({super.key, required this.icon, required this.label, this.color, this.maxLines = 3});
  final IconData icon;
  final String label;
  final Color? color;
  final int maxLines;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 24.sp, color: ColorName.gray77),
      SizedBox(width: 14.w),
      Expanded(
        child: AppText(
          label,
          fontSize: 16,
          fontWeight: FontWeight.w500,
          textColor: color ?? ColorName.black07,
          textAlign: TextAlign.left,
          maxLines: maxLines,
        ),
      ),
    ],
  );
}

/// Dòng nhãn xám ↔ giá trị đậm (app cũ: _SummaryRow).
class SummaryRow extends StatelessWidget {
  const SummaryRow({super.key, required this.label, required this.value, this.bold = false});
  final String label;
  final String value;
  final bool bold;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: AppText(
          label,
          fontSize: bold ? 16 : 14,
          textColor: bold ? ColorName.black07 : ColorName.gray77,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
          textAlign: TextAlign.left,
        ),
      ),
      AppText(
        value,
        fontSize: bold ? 16 : 14,
        fontWeight: FontWeight.w700,
        textColor: ColorName.black07,
        textAlign: TextAlign.right,
      ),
    ],
  );
}

/// Nhãn bo 14 viền xám (app cũ: _InfoChip ở đầu chi tiết dự án).
class InfoChip extends StatelessWidget {
  const InfoChip({super.key, required this.icon, required this.label, this.iconColor, this.onTap});
  final IconData icon;
  final String label;
  final Color? iconColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Container(
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 10.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14.r),
        border: Border.all(color: ColorName.grayE8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18.sp, color: iconColor ?? ColorName.gray99),
          SizedBox(width: 8.w),
          Flexible(
            child: AppText(
              label,
              fontSize: 14,
              fontWeight: FontWeight.w600,
              textColor: ColorName.black07,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Chip trạng thái nhỏ có nền nhạt cùng màu (app cũ: _EstimateStatusChip / _ProposalStatusChip).
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.h),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(999.r)),
    child: AppText(label, fontSize: 12, fontWeight: FontWeight.w700, textColor: color, maxLines: 1, enableAutoResize: true),
  );
}

/// Tab chưa có gì (app cũ: _TabPlaceholder): vòng tròn icon + tiêu đề + mô tả + nút tuỳ chọn.
class TabPlaceholder extends StatelessWidget {
  const TabPlaceholder({super.key, required this.title, this.message, this.icon = Icons.layers_outlined, this.action});
  final String title;
  final String? message;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: 32.w, vertical: 24.h),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: EdgeInsets.all(18.r),
            decoration: const BoxDecoration(color: ColorName.whiteEE, shape: BoxShape.circle),
            child: Icon(icon, size: 30.sp, color: ColorName.gray99),
          ),
          SizedBox(height: 18.h),
          AppText(title, fontSize: 20, fontWeight: FontWeight.w700, textColor: ColorName.black07, maxLines: 2),
          if (message != null) ...[SizedBox(height: 8.h), AppText(message, textColor: ColorName.gray77, maxLines: 4)],
          if (action != null) ...[SizedBox(height: 20.h), action!],
        ],
      ),
    ),
  );
}

/// Lề chuẩn của danh sách trong tab chi tiết dự án.
EdgeInsets tabListPadding() => EdgeInsets.fromLTRB(UIConst.horizontalPadding.w, 8.h, UIConst.horizontalPadding.w, 24.h);
