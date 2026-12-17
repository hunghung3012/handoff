import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../common/common.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/result/result.dart';
import '../data/room_conditions_repository.dart';
import '../domain/room_condition.dart';
import 'condition_widgets.dart';
import 'room_condition_controller.dart';
import 'room_condition_screen.dart';

/// Khu vực của dự án (id, tên) để dựng thẻ, kể cả khu vực chưa có ảnh tình trạng.
typedef LoadRooms = Future<Result<List<(String, String)>>> Function();

/// Tải ảnh khảo sát cho 1 khu vực → id ảnh.
typedef UploadForRoom = Future<Result<String>> Function(String roomId, List<int> bytes, String filename);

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
    final ctl = RoomConditionController(
      repo: widget.repo,
      projectId: widget.projectId,
      roomId: roomId,
      uploadPhoto: (bytes, filename) => widget.uploadPhoto(roomId, bytes, filename),
      initial: _conds[roomId] ?? RoomCondition(roomId: roomId, roomName: name),
    );
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => RoomConditionScreen(controller: ctl, canEdit: widget.canEdit),
      ),
    );
    ctl.dispose();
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
            _RoomRow(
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

class _RoomRow extends StatelessWidget {
  const _RoomRow({super.key, required this.name, required this.cond, required this.onTap, required this.canEdit});
  final String name;
  final RoomCondition? cond;
  final VoidCallback onTap;
  final bool canEdit;

  @override
  Widget build(BuildContext context) {
    final c = cond;
    final has = c != null && !c.empty;
    return InkWell(
      onTap: has || canEdit ? onTap : null,
      borderRadius: BorderRadius.circular(14.r),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 12.h),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: AppText(name, fontSize: 15, fontWeight: FontWeight.w700, textAlign: TextAlign.left),
                ),
                if (!has)
                  Flexible(
                    child: AppText(
                      canEdit ? '+ Thêm ảnh tình trạng' : 'Chưa có',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      textColor: canEdit ? ColorName.primary : ColorName.gray99,
                    ),
                  )
                else if (c.progress.running)
                  AppText(
                    '${c.progress.percent}%',
                    key: const Key('condition-percent'),
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    textColor: ColorName.primary,
                  )
                else
                  _status(c),
                if (has) Icon(Icons.chevron_right_rounded, color: ColorName.grayAA, size: 22.sp),
              ],
            ),
            if (has) ...[
              SizedBox(height: 10.h),
              Row(
                children: [
                  for (final t in c.thumbs)
                    Padding(
                      padding: EdgeInsets.only(right: 6.w),
                      child: ConditionThumbTile(url: t.thumbUrl, status: t.status, hasDefect: t.hasDefect, size: 44),
                    ),
                  if (c.photoCount > c.thumbs.length)
                    AppText('+${c.photoCount - c.thumbs.length}', fontSize: 13, textColor: ColorName.gray77),
                ],
              ),
              if (c.progress.running) ...[SizedBox(height: 10.h), ConditionProgressBar(progress: c.progress)],
              if (c.checked.isNotEmpty) ...[
                SizedBox(height: 10.h),
                Wrap(
                  spacing: 6.w,
                  runSpacing: 6.h,
                  children: [
                    for (final f in c.checked.take(4))
                      Container(
                        padding: EdgeInsets.symmetric(horizontal: 9.w, vertical: 4.h),
                        decoration: BoxDecoration(
                          color: f.color.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 7.r,
                              height: 7.r,
                              decoration: BoxDecoration(color: f.color, shape: BoxShape.circle),
                            ),
                            SizedBox(width: 5.w),
                            AppText(f.labelVi, fontSize: 12, fontWeight: FontWeight.w600, textColor: f.color),
                          ],
                        ),
                      ),
                    if (c.checked.length > 4)
                      AppText('+${c.checked.length - 4}', fontSize: 12, textColor: ColorName.gray77),
                  ],
                ),
              ] else if (!c.progress.running) ...[
                SizedBox(height: 8.h),
                const AppText(
                  'Không thấy lỗi rõ',
                  fontSize: 12.5,
                  textColor: ColorName.gray77,
                  textAlign: TextAlign.left,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _status(RoomCondition c) {
    final ok = c.confirmed && !c.needsConfirm;
    final color = ok ? defectColor('Algae') : defectColor('Stain');
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 3.h),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(99)),
      child: AppText(
        ok ? 'Đã xác nhận' : 'Chưa xác nhận',
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        textColor: color,
      ),
    );
  }
}
