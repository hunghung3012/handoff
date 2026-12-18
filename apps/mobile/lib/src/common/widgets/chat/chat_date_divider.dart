import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../gen/colors.gen.dart';

/// E7 [5]: nhãn ngày giữa các nhóm tin nhắn.
class ChatDateDivider extends StatelessWidget {
  const ChatDateDivider(this.date, {super.key, this.now});
  final DateTime date;
  final DateTime? now;

  String get label {
    final d = date.toLocal();
    final n = (now ?? DateTime.now()).toLocal();
    final days = DateTime.utc(n.year, n.month, n.day).difference(DateTime.utc(d.year, d.month, d.day)).inDays;
    if (days == 0) return 'Hôm nay';
    if (days == 1) return 'Hôm qua';
    String two(int v) => v.toString().padLeft(2, '0');
    final day = '${two(d.day)}/${two(d.month)}';
    if (days > 1 && days < 7) {
      const weekdays = ['Thứ Hai', 'Thứ Ba', 'Thứ Tư', 'Thứ Năm', 'Thứ Sáu', 'Thứ Bảy', 'Chủ nhật'];
      return '${weekdays[d.weekday - 1]}, $day';
    }
    return '$day/${d.year}';
  }

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 4.h),
      decoration: BoxDecoration(color: ColorName.grayF3, borderRadius: BorderRadius.circular(16.r)),
      child: Text(label, style: TextStyle(fontSize: 12.sp, color: ColorName.gray77)),
    ),
  );
}
