import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../common/common.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/result/result.dart';
import '../data/room_conditions_repository.dart';
import '../domain/room_condition.dart';

/// Khu vực của dự án (id, tên) để dựng tóm tắt tình trạng tường.
typedef LoadRooms = Future<Result<List<(String, String)>>> Function();

/// B6 [3.3]: chuỗi tóm tắt tình trạng tường 1–2 dòng ở tab Dự toán.
String? conditionsSummaryText(List<(String id, String name)> rooms, Map<String, RoomCondition> conds) {
  if (rooms.isEmpty) return null;
  final withPhotos = [
    for (final (id, name) in rooms)
      if (conds[id] case final c? when !c.empty) (id, name, c),
  ];
  if (withPhotos.isEmpty) return 'Hiện trạng tường: chưa khảo sát';

  final parts = <String>[];
  final withDefects = [
    for (final (_, name, c) in withPhotos)
      if (c.checked.isNotEmpty) (name, c.checked),
  ];
  if (withDefects.isNotEmpty) {
    for (final (name, checked) in withDefects.take(2)) {
      final labels = [for (final f in checked.take(2)) f.labelVi];
      final extra = checked.length > 2 ? ', +${checked.length - 2}' : '';
      parts.add('$name (${labels.join(', ')}$extra)');
    }
    if (withDefects.length > 2) {
      parts.add('+${withDefects.length - 2} phòng có lỗi');
    }
  } else {
    parts.add('không thấy lỗi rõ');
  }

  final running = withPhotos.where((e) => e.$3.progress.running).length;
  if (running > 0) parts.add('$running phòng đang phân tích');

  final unconfirmed = withPhotos.where((e) => !e.$3.confirmed || e.$3.needsConfirm).length;
  if (unconfirmed > 0) parts.add('$unconfirmed phòng chưa xác nhận');

  return 'Hiện trạng tường: ${parts.join(' · ')}';
}

/// B6 [3.3]: thẻ tóm tắt tình trạng tường 1–2 dòng ở tab Dự toán + nút Chi tiết sang tab Khu vực.
class RoomConditionsSummary extends StatefulWidget {
  const RoomConditionsSummary({
    super.key,
    required this.projectId,
    required this.repo,
    required this.loadRooms,
    this.onOpenRooms,
    this.pollEvery = const Duration(seconds: 2),
  });

  final String projectId;
  final RoomConditionsRepository repo;
  final LoadRooms loadRooms;
  final VoidCallback? onOpenRooms;
  final Duration pollEvery;

  @override
  State<RoomConditionsSummary> createState() => _RoomConditionsSummaryState();
}

class _RoomConditionsSummaryState extends State<RoomConditionsSummary> {
  List<(String, String)>? _rooms;
  Map<String, RoomCondition> _conds = {};
  ApiException? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final rooms = await widget.loadRooms();
    final conds = await widget.repo.list(widget.projectId);
    if (!mounted) return;
    setState(() {
      rooms.when(ok: (v) => _rooms = v, err: (e) => _error = e);
      conds.when(ok: (v) => _conds = {for (final c in v) c.roomId: c}, err: (e) => _error = e);
    });
    _timer?.cancel();
    if (_conds.values.any((c) => c.progress.running)) _timer = Timer(widget.pollEvery, _load);
  }

  @override
  Widget build(BuildContext context) {
    final rooms = _rooms;
    if (rooms == null || rooms.isEmpty || (_error != null && _conds.isEmpty)) return const SizedBox.shrink();
    final summary = conditionsSummaryText(rooms, _conds);
    if (summary == null) return const SizedBox.shrink();

    final baseStyle = TextStyle(fontSize: 12.5.sp, color: ColorName.gray55, height: 1.35);
    final match = RegExp(r'\d+ phòng chưa xác nhận$').firstMatch(summary);
    final textWidget = match == null
        ? Text(summary, maxLines: 2, overflow: TextOverflow.ellipsis, style: baseStyle)
        : Text.rich(
            TextSpan(
              children: [
                TextSpan(text: summary.substring(0, match.start)),
                TextSpan(
                  text: match.group(0),
                  style: TextStyle(color: defectColor('Stain'), fontWeight: FontWeight.w600),
                ),
              ],
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: baseStyle,
          );

    return Container(
      key: const Key('conditions-summary'),
      width: double.infinity,
      margin: EdgeInsets.only(bottom: 12.h),
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16.r),
        border: Border.all(color: ColorName.grayE8.withValues(alpha: 0.8)),
      ),
      child: Row(
        children: [
          Icon(Icons.wallpaper_rounded, color: ColorName.primary, size: 18.sp),
          SizedBox(width: 8.w),
          Expanded(child: textWidget),
          TextButton(
            key: const Key('conditions-summary-open'),
            onPressed: widget.onOpenRooms,
            style: TextButton.styleFrom(
              padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 4.h),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('Chi tiết'),
          ),
        ],
      ),
    );
  }
}
