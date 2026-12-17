import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../common/common.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/result/result.dart';
import '../data/room_conditions_repository.dart';
import '../domain/room_condition.dart';
import 'room_condition_tile.dart';

export 'room_condition_tile.dart' show UploadForRoom;

/// Khu vực của dự án (id, tên) để dựng thẻ, kể cả khu vực chưa có ảnh tình trạng.
typedef LoadRooms = Future<Result<List<(String, String)>>> Function();

/// B6: mục "Tình trạng phòng" ở tab Dự toán. Mỗi khu vực 1 dòng: chưa có ảnh → nút thêm; đang phân tích → thanh %;
/// xong → ảnh nhỏ + chip lỗi đang tick + nhãn đã / chưa xác nhận. Chạm → trang tình trạng.
class RoomConditionsSection extends StatefulWidget {
  const RoomConditionsSection({
    super.key,
    required this.projectId,
    required this.repo,
    required this.loadRooms,
    required this.uploadPhoto,
    this.canEdit = true,
    this.pollEvery = const Duration(seconds: 2),
  });
  final String projectId;
  final RoomConditionsRepository repo;
  final LoadRooms loadRooms;
  final UploadForRoom uploadPhoto;
  final bool canEdit;
  final Duration pollEvery;

  @override
  State<RoomConditionsSection> createState() => _RoomConditionsSectionState();
}

class _RoomConditionsSectionState extends State<RoomConditionsSection> {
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

  Future<void> _open(String roomId, String name) async {
    await openRoomCondition(
      context,
      repo: widget.repo,
      projectId: widget.projectId,
      roomId: roomId,
      roomName: name,
      current: _conds[roomId],
      uploadPhoto: widget.uploadPhoto,
      canEdit: widget.canEdit,
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final rooms = _rooms;
    // Mục phụ của tab Dự toán: lỗi tải / chưa có khu vực thì ẩn, không chắn danh sách dự toán.
    if (rooms == null || rooms.isEmpty || (_error != null && _conds.isEmpty)) return const SizedBox.shrink();
    return Container(
      key: const Key('room-conditions'),
      width: double.infinity,
      margin: EdgeInsets.only(bottom: 12.h),
      padding: EdgeInsets.fromLTRB(16.w, 16.h, 16.w, 8.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24.r),
        border: Border.all(color: ColorName.grayE8.withValues(alpha: 0.8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.wallpaper_rounded, color: ColorName.primary, size: 20.sp),
              SizedBox(width: 8.w),
              const Expanded(
                child: AppText(
                  'Tình trạng phòng',
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  textAlign: TextAlign.left,
                ),
              ),
            ],
          ),
          SizedBox(height: 2.h),
          const AppText(
            'Chụp chỗ tường hư để model tìm lỗi. AI dự toán sẽ đọc mục này.',
            fontSize: 12.5,
            textColor: ColorName.gray77,
            textAlign: TextAlign.left,
          ),
          SizedBox(height: 6.h),
          for (final (i, (id, name)) in rooms.indexed) ...[
            if (i > 0) const Divider(height: 1, color: ColorName.grayF0),
            RoomConditionTile(
              key: Key('condition-room-$id'),
              name: name,
              cond: _conds[id],
              canEdit: widget.canEdit,
              onTap: () => _open(id, name),
            ),
          ],
        ],
      ),
    );
  }
}
