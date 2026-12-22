import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../state/skeleton.dart';

/// C5 [5]: khung xương mờ có shimmer cho mọi "bảng" AI đang sinh (danh sách vật liệu, bảng nhập vật liệu).
/// Thẻ cùng bo góc / padding / bóng với thẻ kết quả thật; tiêu đề là chữ thật (không shimmer) + `…` động.
/// Mỗi dòng có các khối xám theo [columns] (tỉ lệ bề rộng; cột thứ 2 có thêm 1 dòng phụ, cột cuối canh phải).
/// [action]: thêm 1 khối nút (khớp nút "Xem danh sách" của thẻ thật) để khi thay không nhảy bố cục.
class AiSkeletonTable extends StatelessWidget {
  const AiSkeletonTable({
    super.key,
    this.text = 'Đang lập danh sách vật liệu…',
    this.rows = 4,
    this.columns = const [0.28, 0.46, 0.18],
    this.action = false,
    this.icon = Icons.view_list_rounded,
  });

  final String text;
  final int rows;
  final List<double> columns;
  final bool action;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = text.endsWith('…') ? text.substring(0, text.length - 1) : text;
    return Semantics(
      label: label,
      container: true,
      child: Container(
        key: const Key('ai-skeleton-table'),
        width: double.infinity,
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(16.r),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.07), blurRadius: 8, offset: const Offset(0, 2)),
          ],
        ),
        padding: EdgeInsets.fromLTRB(16.w, 14.h, 16.w, 14.h),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(icon, size: 16.sp, color: scheme.primary),
                SizedBox(width: 6.w),
                Flexible(child: _Dots(text: label)),
              ],
            ),
            SizedBox(height: 12.h),
            Shimmer(
              child: LayoutBuilder(
                builder: (_, box) => Column(
                  children: [
                    for (var r = 0; r < rows; r++) _row(box.maxWidth, r),
                    if (action) ...[SizedBox(height: 6.h), Bone(height: 44.h, radius: 30.r)],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(double w, int r) {
    final last = columns.length - 1;
    return Padding(
      key: ValueKey('ai-skeleton-row-$r'),
      padding: EdgeInsets.only(bottom: 10.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, c) in columns.indexed) ...[
            if (i == last) const Spacer(),
            Column(
              crossAxisAlignment: i == last ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              children: [
                // Bề rộng lệch nhẹ theo dòng cho tự nhiên.
                Bone(width: w * c * (r.isOdd ? 0.85 : 1), height: 12.h),
                if (i == 1) ...[SizedBox(height: 5.h), Bone(width: w * 0.30 * (r.isOdd ? 0.8 : 1), height: 8.h)],
              ],
            ),
            if (i < last - 1) SizedBox(width: w * 0.03),
          ],
        ],
      ),
    );
  }
}

/// C5 [5]: 2–3 viên thuốc xám (khối câu hỏi lựa chọn đang sinh).
class AiSkeletonChoices extends StatelessWidget {
  const AiSkeletonChoices({super.key, this.count = 3});
  final int count;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Đang soạn câu hỏi',
    container: true,
    child: Shimmer(
      child: LayoutBuilder(
        builder: (_, box) => Wrap(
          key: const Key('ai-skeleton-choices'),
          spacing: 8.w,
          runSpacing: 8.h,
          children: [
            for (var i = 0; i < count; i++)
              Bone(width: box.maxWidth * (0.30 + (i % 3) * 0.05), height: 32.h, radius: 16.r),
          ],
        ),
      ),
    ),
  );
}

/// Chữ thật + "…" chạy (., .., ...) cho tiêu đề khung chờ.
class _Dots extends StatefulWidget {
  const _Dots({required this.text});
  final String text;
  @override
  State<_Dots> createState() => _DotsState();
}

class _DotsState extends State<_Dots> {
  Timer? _t;
  int _n = 3;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(milliseconds: 400), (_) => setState(() => _n = (_n + 1) % 4));
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    // Luôn đủ 3 chấm (chấm chưa tới trong suốt) để chữ không nhích.
    return Text.rich(
      TextSpan(
        style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w500, color: color),
        children: [
          TextSpan(text: widget.text),
          TextSpan(text: '.' * _n),
          TextSpan(
            text: '.' * (3 - _n),
            style: const TextStyle(color: Colors.transparent),
          ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}
