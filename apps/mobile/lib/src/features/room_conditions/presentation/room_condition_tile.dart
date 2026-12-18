import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../common/common.dart';
import '../../../core/result/result.dart';
import '../data/room_conditions_repository.dart';
import '../domain/room_condition.dart';
import 'condition_widgets.dart';
import 'room_condition_controller.dart';
import 'room_condition_screen.dart';

/// Tải ảnh khảo sát cho 1 khu vực → id ảnh.
typedef UploadForRoom = Future<Result<String>> Function(String roomId, List<int> bytes, String filename);

/// B6 [3.1]: mở trang tình trạng 1 phòng, tự khởi tạo và huỷ controller sau khi đóng.
Future<void> openRoomCondition(
  BuildContext context, {
  required RoomConditionsRepository repo,
  required String projectId,
  required String roomId,
  required String roomName,
  RoomCondition? current,
  required UploadForRoom uploadPhoto,
  required bool canEdit,
}) async {
  final ctl = RoomConditionController(
    repo: repo,
    projectId: projectId,
    roomId: roomId,
    uploadPhoto: (bytes, filename) => uploadPhoto(roomId, bytes, filename),
    initial: current ?? RoomCondition(roomId: roomId, roomName: roomName),
  );
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => RoomConditionScreen(controller: ctl, canEdit: canEdit),
    ),
  );
  ctl.dispose();
}

/// B6 [3.1]: khối tóm tắt tình trạng tường của 1 phòng (ảnh nhỏ, %, chip lỗi, nhãn xác nhận; chạm để mở trang chi tiết).
class RoomConditionTile extends StatelessWidget {
  const RoomConditionTile({
    super.key,
    required this.name,
    this.cond,
    required this.onTap,
    required this.canEdit,
    this.showName = true,
  });

  final String name;
  final RoomCondition? cond;
  final VoidCallback onTap;
  final bool canEdit;
  final bool showName;

  @override
  Widget build(BuildContext context) {
    final c = cond;
    final has = c != null && !c.empty;
    return InkWell(
      onTap: has || canEdit ? onTap : null,
      borderRadius: BorderRadius.circular(14.r),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: showName ? 12.h : 6.h),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            /// UI [2]: giữ trạng thái và lời mời chụp sát lề phải của thẻ.
            Row(
              children: [
                Expanded(
                  child: AppText(
                    showName ? name : 'Tình trạng tường',
                    fontSize: showName ? 15 : 13.5,
                    fontWeight: FontWeight.w700,
                    textColor: showName ? null : ColorName.gray55,
                    textAlign: TextAlign.left,
                  ),
                ),
                if (!has)
                  Flexible(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: AppText(
                        canEdit ? '+ Chụp tình trạng tường' : 'Chưa có',
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        textColor: canEdit ? ColorName.primary : ColorName.gray99,
                        textAlign: TextAlign.right,
                      ),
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
