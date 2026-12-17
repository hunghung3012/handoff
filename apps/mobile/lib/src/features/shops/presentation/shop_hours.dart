import 'package:flutter/material.dart';

import '../domain/shop.dart';

/// Dòng giờ mở cửa trên thẻ cửa hàng (C7). Thu gọn: chấm xanh / đỏ + "Đang mở · Hôm nay: 06:00–17:00 ⌄", bấm cả dòng
/// để xổ lịch Thứ 2 → Chủ nhật (hôm nay tô đậm). Dữ liệu đã chuẩn hoá ở gateway (openNow, todayHours, weeklyHours),
/// widget chỉ vẽ. Không có giờ → chữ xám "Chưa có thông tin giờ mở cửa", không xổ.
class ShopHours extends StatefulWidget {
  const ShopHours({super.key, required this.shop});
  final Shop shop;

  static const openColor = Color(0xFF16A34A);
  static const closedColor = Color(0xFFDC2626);

  @override
  State<ShopHours> createState() => _ShopHoursState();
}

class _ShopHoursState extends State<ShopHours> {
  bool _open = false;

  static bool _closedAllDay(String? h) => h != null && RegExp(r'^(đóng cửa|đóng|closed)$', caseSensitive: false).hasMatch(h.trim());
  static bool _allDay(String? h) =>
      h != null && RegExp(r'^(mở cửa cả ngày|mở cả ngày|open 24 hours|24/7)$', caseSensitive: false).hasMatch(h.trim());

  @override
  Widget build(BuildContext context) {
    final s = widget.shop;
    final week = s.weeklyHours;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final muted = onSurface.withValues(alpha: 0.55);
    if (week == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text('Chưa có thông tin giờ mở cửa', key: Key('hours-none-${s.id}'), style: TextStyle(fontSize: 13, color: muted)),
      );
    }

    final color = switch (s.openNow) {
      true => ShopHours.openColor,
      false => ShopHours.closedColor,
      null => null,
    };
    final today = s.todayHours;
    final String summary = switch ((s.openNow, today)) {
      (_, null) => 'Hôm nay: chưa rõ giờ',
      (false, final h?) when _closedAllDay(h) => 'Đã đóng cửa hôm nay',
      (_, final h?) when _allDay(h) => h,
      (_, final h?) => 'Hôm nay: $h',
    };
    final status = switch (s.openNow) {
      true => 'Đang mở',
      false when !_closedAllDay(today) => 'Đã đóng',
      _ => null,
    };

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InkWell(
        key: Key('hours-${s.id}'),
        borderRadius: BorderRadius.circular(6),
        onTap: () => setState(() => _open = !_open),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            if (color != null) ...[
              Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  if (status != null) ...[
                    TextSpan(text: status, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
                    const TextSpan(text: ' · '),
                  ],
                  TextSpan(
                    text: summary,
                    style: summary == 'Đã đóng cửa hôm nay' ? TextStyle(color: color, fontWeight: FontWeight.w600) : null,
                  ),
                ]),
                style: TextStyle(fontSize: 13, color: onSurface.withValues(alpha: 0.75)),
              ),
            ),
            AnimatedRotation(
              turns: _open ? 0.5 : 0,
              duration: const Duration(milliseconds: 200),
              child: Icon(Icons.keyboard_arrow_down, size: 20, color: muted),
            ),
          ]),
        ),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        alignment: Alignment.topCenter,
        child: !_open
            ? const SizedBox(width: double.infinity)
            : Container(
                key: Key('week-${s.id}'),
                margin: const EdgeInsets.only(top: 2, bottom: 4),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: onSurface.withValues(alpha: 0.04), borderRadius: BorderRadius.circular(8)),
                child: Column(children: [for (final d in week) _dayRow(d, onSurface, muted, color)]),
              ),
      ),
    ]);
  }

  Widget _dayRow(DayHours d, Color onSurface, Color muted, Color? todayColor) {
    final style = TextStyle(
      fontSize: d.isToday ? 13 : 12.5,
      fontWeight: d.isToday ? FontWeight.w700 : FontWeight.w400,
      color: d.isToday ? onSurface : muted,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 2),
      decoration: d.isToday && todayColor != null
          ? BoxDecoration(border: Border(left: BorderSide(color: todayColor, width: 2)))
          : null,
      child: Padding(
        padding: EdgeInsets.only(left: d.isToday && todayColor != null ? 6 : 8),
        child: Row(children: [
          SizedBox(width: 120, child: Text(d.isToday ? '${d.day} (Hôm nay)' : d.day, style: style)),
          Expanded(child: Text(d.hours ?? '—', style: style, textAlign: TextAlign.right)),
        ]),
      ),
    );
  }
}
