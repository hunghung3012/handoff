import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../common/common.dart';
import '../domain/room_condition.dart';
import 'condition_widgets.dart';
import 'room_condition_controller.dart';

/// Màn ảnh theo 1 loại lỗi: vuốt qua các ảnh có lỗi đó, vùng lỗi khoanh khung màu + nhãn %.
/// Ảnh phân tích xong sau có lỗi này thì tự thêm vào (cùng controller với trang tình trạng).
/// [label] = null: xem mọi lỗi của 1 ảnh ([photoId]).
class FindingPhotosScreen extends StatefulWidget {
  const FindingPhotosScreen({super.key, required this.controller, this.label, this.photoId, this.canEdit = true});
  final RoomConditionController controller;
  final String? label;
  final String? photoId;
  final bool canEdit;

  @override
  State<FindingPhotosScreen> createState() => _FindingPhotosScreenState();
}

class _FindingPhotosScreenState extends State<FindingPhotosScreen> {
  late final PageController _page;
  int _index = 0;

  RoomConditionController get c => widget.controller;

  List<ConditionPhoto> _photos(RoomCondition d) {
    final l = widget.label;
    if (l != null) return d.photosWith(l);
    return [
      for (final p in d.photos)
        if (p.id == widget.photoId) p,
    ];
  }

  @override
  void initState() {
    super.initState();
    _page = PageController();
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) {
      final d = c.data;
      final photos = d == null ? const <ConditionPhoto>[] : _photos(d);
      final finding = d?.findings.where((f) => f.label == widget.label).firstOrNull;
      final title = finding?.labelVi ?? (widget.label == null ? 'Ảnh tình trạng' : widget.label!);
      final i = photos.isEmpty ? 0 : _index.clamp(0, photos.length - 1);
      return Scaffold(
        backgroundColor: const Color(0xFF0F172A),
        appBar: AppBar(
          backgroundColor: const Color(0xFF0F172A),
          foregroundColor: Colors.white,
          title: Row(
            children: [
              if (widget.label != null) ...[DefectBadge(label: widget.label!, size: 28), SizedBox(width: 10.w)],
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(fontSize: 17.sp, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
        body: Column(
          children: [
            if (c.running)
              Padding(
                padding: EdgeInsets.fromLTRB(16.w, 4.h, 16.w, 8.h),
                child: Theme(
                  data: ThemeData.dark(),
                  child: ConditionProgressBar(
                    progress: d?.progress ?? const ConditionProgress(),
                    uploading: c.uploading,
                  ),
                ),
              ),
            Expanded(
              child: photos.isEmpty
                  ? Center(
                      child: Text(
                        'Không còn ảnh nào có lỗi này',
                        style: TextStyle(color: Colors.white70, fontSize: 14.sp),
                      ),
                    )
                  : PageView.builder(
                      key: const Key('finding-pages'),
                      controller: _page,
                      itemCount: photos.length,
                      onPageChanged: (v) => setState(() => _index = v),
                      itemBuilder: (_, k) => Padding(
                        padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
                        child: InteractiveViewer(
                          maxScale: 4,
                          child: DefectImage(photo: photos[k], only: widget.label),
                        ),
                      ),
                    ),
            ),
            if (photos.length > 1)
              Padding(
                padding: EdgeInsets.only(bottom: 8.h),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var k = 0; k < photos.length; k++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: EdgeInsets.symmetric(horizontal: 3.w),
                        width: k == i ? 18.w : 6.w,
                        height: 6.w,
                        decoration: BoxDecoration(
                          color: k == i ? Colors.white : Colors.white38,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                  ],
                ),
              ),
            if (photos.isNotEmpty) _info(photos[i], finding, photos.length, i),
          ],
        ),
      );
    },
  );

  Widget _info(ConditionPhoto p, ConditionFinding? finding, int total, int i) => Container(
    width: double.infinity,
    padding: EdgeInsets.fromLTRB(16.w, 14.h, 16.w, 12.h),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.vertical(top: Radius.circular(22.r)),
    ),
    child: SafeArea(
      top: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppText('Ảnh ${i + 1} / $total', fontSize: 13, textColor: ColorName.gray77, textAlign: TextAlign.left),
          SizedBox(height: 8.h),
          // Mọi lỗi model thấy trong ảnh này (lỗi đang xem đậm hơn).
          Wrap(
            spacing: 6.w,
            runSpacing: 6.h,
            children: [
              for (final f in p.findings)
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.h),
                  decoration: BoxDecoration(
                    color: defectColor(f.label).withValues(alpha: f.label == widget.label ? 0.2 : 0.08),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: AppText(
                    '${f.labelVi} ${pct(f.maxConfidence)}',
                    fontSize: 12.5,
                    fontWeight: f.label == widget.label ? FontWeight.w700 : FontWeight.w500,
                    textColor: defectColor(f.label),
                  ),
                ),
              if (p.findings.isEmpty)
                const AppText('Không thấy lỗi rõ trong ảnh này', fontSize: 12.5, textColor: ColorName.gray77),
            ],
          ),
          if (finding != null) ...[
            SizedBox(height: 6.h),
            CheckboxListTile(
              key: const Key('keep-finding'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              activeColor: ColorName.primary,
              value: finding.checked,
              onChanged: !widget.canEdit || c.busyLabels.contains(finding.label)
                  ? null
                  : (v) async {
                      final m = await c.toggle(finding.label, v ?? false);
                      if (m != null && mounted) context.toast(m);
                    },
              title: AppText(
                'Giữ "${finding.labelVi}" trong tình trạng phòng',
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                textAlign: TextAlign.left,
              ),
              subtitle: AppText(
                'Bỏ tick nếu model nhận nhầm. Áp dụng cho mọi ảnh của khu vực.',
                fontSize: 12,
                textColor: ColorName.gray77,
                textAlign: TextAlign.left,
              ),
            ),
          ],
        ],
      ),
    ),
  );
}
