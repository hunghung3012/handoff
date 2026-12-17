import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../common/common.dart';
import '../domain/room_condition.dart';
import 'condition_widgets.dart';
import 'finding_photos_screen.dart';
import 'room_condition_controller.dart';

/// B6: trang tình trạng 1 khu vực. Thêm ảnh → % phân tích → lỗi hiện dần (mặc định tick) → bấm lỗi xem ảnh có
/// khung → bỏ tick lỗi sai → Xác nhận (AI dự toán đọc). Thêm ảnh lúc nào cũng được (gộp vào, xác nhận lại).
class RoomConditionScreen extends StatefulWidget {
  const RoomConditionScreen({super.key, required this.controller, this.canEdit = true});
  final RoomConditionController controller;
  final bool canEdit;

  @override
  State<RoomConditionScreen> createState() => _RoomConditionScreenState();
}

class _RoomConditionScreenState extends State<RoomConditionScreen> {
  RoomConditionController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.refresh();
  }

  void _msg(String? m) {
    if (m != null && mounted) context.toast(m);
  }

  Future<void> _photoActions(ConditionPhoto p) async {
    final action = await showCupertinoModalPopup<String>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        actions: [
          if (p.findings.isNotEmpty || p.status == 'done')
            CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx, 'view'), child: const Text('Xem ảnh')),
          if (p.failed && widget.canEdit)
            CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(ctx, 'retry'),
              child: const Text('Phân tích lại'),
            ),
          if (widget.canEdit)
            CupertinoActionSheetAction(
              isDestructiveAction: true,
              onPressed: () => Navigator.pop(ctx, 'remove'),
              child: const Text('Bỏ ảnh này'),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Huỷ')),
      ),
    );
    switch (action) {
      case 'view':
        if (mounted) _openViewer(photo: p);
      case 'retry':
        _msg(await c.retry(p.id));
      case 'remove':
        _msg(await c.remove(p.id));
    }
  }

  void _openViewer({String? label, ConditionPhoto? photo}) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => FindingPhotosScreen(controller: c, label: label, photoId: photo?.id, canEdit: widget.canEdit),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) {
      final d = c.data;
      return Scaffold(
        backgroundColor: ColorName.grayF3,
        appBar: AppPageHeader(title: d == null ? 'Tình trạng phòng' : 'Tình trạng · ${d.roomName}'),
        body: d == null
            ? (c.error != null
                  ? TabPlaceholder(
                      title: 'Không tải được tình trạng',
                      message: c.error!.message,
                      icon: Icons.cloud_off_outlined,
                      action: TextButton(onPressed: c.refresh, child: const Text('Thử lại')),
                    )
                  : const SkeletonList.cards(count: 2, lines: 3))
            : RefreshIndicator(onRefresh: c.refresh, child: _body(d)),
        bottomNavigationBar: d == null || d.empty || !widget.canEdit ? null : _confirmBar(d),
      );
    },
  );

  Widget _body(RoomCondition d) => ListView(
    padding: EdgeInsets.fromLTRB(16.w, 16.h, 16.w, 24.h),
    children: [
      if (d.empty && c.uploading == null)
        _emptyHero()
      else ...[
        _statusCard(d),
        SizedBox(height: 14.h),
        _findingsCard(d),
      ],
      SizedBox(height: 14.h),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.auto_awesome, size: 16.sp, color: ColorName.gray99),
          SizedBox(width: 6.w),
          Expanded(
            child: AppText(
              'AI dự toán sẽ đọc các lỗi còn tick sau khi bạn xác nhận. Kết quả là gợi ý của model, hãy xem ảnh trước khi xác nhận.',
              fontSize: 12.5,
              textColor: ColorName.gray99,
              textAlign: TextAlign.left,
            ),
          ),
        ],
      ),
    ],
  );

  Widget _emptyHero() => Container(
    padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 32.h),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24.r)),
    child: Column(
      children: [
        Container(
          width: 72.r,
          height: 72.r,
          decoration: BoxDecoration(color: ColorName.primary.withValues(alpha: 0.1), shape: BoxShape.circle),
          child: Icon(Icons.wallpaper_rounded, size: 36.sp, color: ColorName.primary),
        ),
        SizedBox(height: 14.h),
        const AppText('Chưa có ảnh tình trạng', fontSize: 17, fontWeight: FontWeight.w700),
        SizedBox(height: 6.h),
        const AppText(
          'Chụp rõ chỗ tường bị nứt, ẩm, bong tróc… Model sẽ khoanh vùng lỗi, bạn chọn lỗi đúng rồi xác nhận.',
          fontSize: 13.5,
          textColor: ColorName.gray77,
        ),
        if (widget.canEdit) ...[
          SizedBox(height: 18.h),
          AppButton(
            key: const Key('condition-add-empty'),
            height: 44,
            title: 'Thêm ảnh tình trạng',
            spacing: 8,
            prefixIcon: Icon(Icons.add_a_photo_outlined, color: Colors.white, size: 18.sp),
            onPressed: () async => _msg(await c.addPhotos()),
          ),
        ],
      ],
    ),
  );

  Widget _statusCard(RoomCondition d) {
    final p = d.progress;
    return Container(
      padding: EdgeInsets.all(16.r),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20.r)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: AppText(
                  '${d.photoCount} ảnh · ${d.checked.length} lỗi đang chọn',
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  textAlign: TextAlign.left,
                ),
              ),
              _ConfirmChip(d: d),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            child: c.running
                ? Padding(
                    padding: EdgeInsets.only(top: 12.h),
                    child: ConditionProgressBar(progress: p, uploading: c.uploading),
                  )
                : const SizedBox(width: double.infinity),
          ),
          SizedBox(height: 14.h),
          SizedBox(
            height: 64.r,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                if (widget.canEdit)
                  Padding(
                    padding: EdgeInsets.only(right: 8.w),
                    child: _AddTile(enabled: c.uploading == null, onTap: () async => _msg(await c.addPhotos())),
                  ),
                for (final ph in d.photos.reversed)
                  Padding(
                    padding: EdgeInsets.only(right: 8.w),
                    child: ConditionThumbTile(
                      key: Key('cphoto-${ph.id}'),
                      url: ph.thumbUrl,
                      status: ph.status,
                      hasDefect: ph.hasDefect,
                      size: 64,
                      onTap: () => _photoActions(ph),
                    ),
                  ),
              ],
            ),
          ),
          if (d.photos.any((x) => x.failed)) ...[
            SizedBox(height: 8.h),
            AppText(
              '${d.photos.where((x) => x.failed).length} ảnh phân tích lỗi: bấm vào ảnh để thử lại hoặc bỏ.',
              fontSize: 12.5,
              textColor: ColorName.gray77,
              textAlign: TextAlign.left,
            ),
          ],
        ],
      ),
    );
  }

  Widget _findingsCard(RoomCondition d) => Container(
    padding: EdgeInsets.fromLTRB(12.w, 14.h, 12.w, 6.h),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20.r)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 6.w),
          child: const AppText('Lỗi phát hiện', fontSize: 16, fontWeight: FontWeight.w800, textAlign: TextAlign.left),
        ),
        SizedBox(height: 4.h),
        for (final (i, f) in d.findings.indexed) ...[
          if (i > 0) const Divider(height: 1, color: ColorName.grayF0),
          FindingRow(
            key: ValueKey(f.label),
            finding: f,
            busy: !widget.canEdit || c.busyLabels.contains(f.label),
            onToggle: (v) async => _msg(await c.toggle(f.label, v)),
            onOpen: () => _openViewer(label: f.label),
          ),
        ],
        if (d.findings.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 18.h, horizontal: 6.w),
            child: Row(
              children: [
                if (c.running)
                  const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                else
                  Icon(Icons.verified_outlined, color: defectColor('Algae'), size: 20.sp),
                SizedBox(width: 10.w),
                Expanded(
                  child: AppText(
                    c.running ? 'Đang tìm lỗi trên ảnh…' : 'Không thấy lỗi rõ (từ 60% trở lên) trong các ảnh.',
                    fontSize: 13.5,
                    textColor: ColorName.gray77,
                    textAlign: TextAlign.left,
                  ),
                ),
              ],
            ),
          )
        else if (c.running)
          Padding(
            padding: EdgeInsets.fromLTRB(6.w, 6.h, 6.w, 10.h),
            child: const AppText(
              'Lỗi ở ảnh tiếp theo sẽ hiện thêm khi phân tích xong…',
              fontSize: 12.5,
              textColor: ColorName.gray99,
              textAlign: TextAlign.left,
            ),
          ),
      ],
    ),
  );

  Widget _confirmBar(RoomCondition d) {
    final done = d.confirmed && !d.needsConfirm;
    final canConfirm = !c.running && d.photos.any((x) => x.status == 'done');
    // Column min: AppButton không tự giới hạn chiều cao, để thẳng vào bottomNavigationBar sẽ chiếm cả màn.
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: EdgeInsets.fromLTRB(16.w, 10.h, 16.w, 10.h),
            color: Colors.white,
            child: AppButton(
              key: const Key('condition-confirm'),
              height: 46,
              width: double.infinity,
              buttonType: done ? ButtonType.outline : ButtonType.normal,
              isLoading: c.confirming,
              isButtonDisabled: !canConfirm,
              title: done
                  ? 'Đã xác nhận · ${d.checked.length} lỗi (xác nhận lại)'
                  : c.running
                  ? 'Chờ phân tích xong để xác nhận'
                  : 'Xác nhận tình trạng (${d.checked.length} lỗi)',
              onPressed: canConfirm ? () async => _msg(await c.confirm()) : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _ConfirmChip extends StatelessWidget {
  const _ConfirmChip({required this.d});
  final RoomCondition d;

  @override
  Widget build(BuildContext context) {
    final ok = d.confirmed && !d.needsConfirm;
    final color = ok ? defectColor('Algae') : defectColor('Stain');
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 9.w, vertical: 3.h),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(99)),
      child: AppText(ok ? 'Đã xác nhận' : 'Chưa xác nhận', fontSize: 12, fontWeight: FontWeight.w600, textColor: color),
    );
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile({required this.onTap, this.enabled = true});
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) => GestureDetector(
    key: const Key('condition-add'),
    onTap: enabled ? onTap : null,
    child: Container(
      width: 64.r,
      height: 64.r,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(color: enabled ? ColorName.primary : ColorName.grayCC, width: 1.5),
        color: ColorName.primary.withValues(alpha: enabled ? 0.06 : 0),
      ),
      child: Icon(Icons.add_a_photo_outlined, color: enabled ? ColorName.primary : ColorName.grayCC, size: 22.sp),
    ),
  );
}
