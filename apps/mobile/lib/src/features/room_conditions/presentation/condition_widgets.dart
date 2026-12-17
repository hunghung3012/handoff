import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../common/common.dart';
import '../domain/room_condition.dart';

/// Thanh % phân tích: chữ "Đang phân tích 2/5 ảnh" + thanh màu chạy mượt.
class ConditionProgressBar extends StatelessWidget {
  const ConditionProgressBar({super.key, required this.progress, this.uploading});
  final ConditionProgress progress;

  /// Đang tải ảnh lên (trước khi phân tích): (đã tải, tổng).
  final (int, int)? uploading;

  @override
  Widget build(BuildContext context) {
    final up = uploading;
    final value = up != null ? (up.$2 == 0 ? 0.0 : up.$1 / up.$2) : progress.percent / 100;
    final label = up != null
        ? 'Đang tải ảnh lên ${up.$1}/${up.$2}'
        : 'Đang phân tích ${progress.done + progress.failed}/${progress.total} ảnh';
    return Column(
      key: const Key('condition-progress'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: AppText(label, fontSize: 13, textColor: ColorName.gray55, textAlign: TextAlign.left),
            ),
            AppText(
              up != null ? '' : '${progress.percent}%',
              fontSize: 13,
              fontWeight: FontWeight.w700,
              textColor: ColorName.primary,
            ),
          ],
        ),
        SizedBox(height: 6.h),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: value.clamp(0, 1)),
            duration: const Duration(milliseconds: 400),
            builder: (_, v, _) => LinearProgressIndicator(
              value: v == 0 ? null : v, // 0 % → chạy vô định cho khỏi trông như đứng im
              minHeight: 8.h,
              backgroundColor: ColorName.grayF0,
              color: ColorName.primary,
            ),
          ),
        ),
      ],
    );
  }
}

/// Chấm / biểu tượng màu của 1 loại lỗi.
class DefectBadge extends StatelessWidget {
  const DefectBadge({super.key, required this.label, this.size = 34});
  final String label;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = defectColor(label);
    return Container(
      width: size.r,
      height: size.r,
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10.r)),
      child: Icon(defectIcons[label] ?? Icons.report_gmailerrorred_outlined, color: c, size: (size * 0.55).sp),
    );
  }
}

/// 1 dòng lỗi: ô tick, biểu tượng màu, tên, số ảnh / vùng, % cao nhất, mũi tên mở ảnh.
class FindingRow extends StatelessWidget {
  const FindingRow({super.key, required this.finding, required this.onToggle, required this.onOpen, this.busy = false});
  final ConditionFinding finding;
  final ValueChanged<bool> onToggle;
  final VoidCallback onOpen;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final f = finding;
    final off = !f.checked;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: off ? 0.5 : 1,
      child: InkWell(
        key: Key('finding-${f.label}'),
        onTap: onOpen,
        borderRadius: BorderRadius.circular(14.r),
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 10.h, horizontal: 4.w),
          child: Row(
            children: [
              SizedBox(
                width: 36.w,
                child: Checkbox(
                  key: Key('tick-${f.label}'),
                  value: f.checked,
                  activeColor: ColorName.primary,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5.r)),
                  onChanged: busy ? null : (v) => onToggle(v ?? false),
                ),
              ),
              SizedBox(width: 6.w),
              DefectBadge(label: f.label),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      f.labelVi,
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w600,
                        color: ColorName.black07,
                        decoration: off ? TextDecoration.lineThrough : null,
                      ),
                    ),
                    SizedBox(height: 2.h),
                    AppText(
                      '${f.photoCount} ảnh · ${f.regionCount} vùng${off ? ' · đã bỏ' : ''}',
                      fontSize: 12.5,
                      textColor: ColorName.gray77,
                      textAlign: TextAlign.left,
                    ),
                  ],
                ),
              ),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 3.h),
                decoration: BoxDecoration(
                  color: f.color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: AppText(pct(f.maxConfidence), fontSize: 12.5, fontWeight: FontWeight.w700, textColor: f.color),
              ),
              Icon(Icons.chevron_right_rounded, color: ColorName.grayAA, size: 22.sp),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ảnh tường + khung các vùng lỗi (ô lưới model thấy). [only] = chỉ khoanh loại lỗi đó.
class DefectImage extends StatelessWidget {
  const DefectImage({super.key, required this.photo, this.only, this.fit = BoxFit.contain});
  final ConditionPhoto photo;
  final String? only;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final p = photo;
    final url = p.url ?? p.thumbUrl;
    if (url == null) return const Center(child: Icon(Icons.broken_image_outlined));
    final w = (p.width ?? 4).toDouble(), h = (p.height ?? 3).toDouble();
    final labels = {
      for (final f in p.findings)
        if (only == null || f.label == only) f.label,
    };
    final tiles = [
      for (final t in p.tiles)
        if (!t.uncertain && labels.contains(t.label)) t,
    ];
    final whole = [
      for (final f in p.findings)
        if (labels.contains(f.label) && (f.wholeImage || !tiles.any((t) => t.label == f.label))) f,
    ];
    return Center(
      child: AspectRatio(
        aspectRatio: w / h,
        child: LayoutBuilder(
          builder: (_, c) => Stack(
            fit: StackFit.expand,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12.r),
                child: Image.network(
                  url,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const ColoredBox(
                    color: ColorName.grayF0,
                    child: Center(child: Icon(Icons.broken_image_outlined)),
                  ),
                ),
              ),
              for (final t in tiles)
                Positioned(
                  left: t.box[0] * c.maxWidth,
                  top: t.box[1] * c.maxHeight,
                  width: (t.box[2] - t.box[0]) * c.maxWidth,
                  height: (t.box[3] - t.box[1]) * c.maxHeight,
                  child: _Box(color: defectColor(t.label), text: '${t.labelVi} ${pct(t.confidence)}'),
                ),
              // Lỗi chỉ thấy ở cả ảnh (không ô nào riêng): nhãn ở góc dưới.
              if (whole.isNotEmpty)
                Positioned(
                  left: 8.w,
                  bottom: 8.h,
                  right: 8.w,
                  child: Wrap(
                    spacing: 6.w,
                    runSpacing: 4.h,
                    children: [
                      for (final f in whole)
                        _Chip(color: defectColor(f.label), text: 'Cả ảnh: ${f.labelVi} ${pct(f.maxConfidence)}'),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({required this.color, required this.text});
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      border: Border.all(color: color, width: 2.5),
      borderRadius: BorderRadius.circular(6.r),
      color: color.withValues(alpha: 0.12),
    ),
    alignment: Alignment.topLeft,
    padding: EdgeInsets.all(3.r),
    child: _Chip(color: color, text: text),
  );
}

class _Chip extends StatelessWidget {
  const _Chip({required this.color, required this.text});
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 2.h),
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6.r)),
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: Colors.white, fontSize: 11.sp, fontWeight: FontWeight.w600),
    ),
  );
}

/// Ảnh nhỏ: đang phân tích (vòng xoay), lỗi (dấu !), có lỗi tường (viền đỏ).
class ConditionThumbTile extends StatelessWidget {
  const ConditionThumbTile({
    super.key,
    required this.url,
    required this.status,
    this.hasDefect = false,
    this.size = 56,
    this.onTap,
  });
  final String? url;
  final String status;
  final bool hasDefect;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      width: size.r,
      height: size.r,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(color: hasDefect ? defectColor('Major_Crack') : ColorName.grayE8, width: hasDefect ? 2 : 1),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(11.r),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (url != null)
              Image.network(
                url!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const ColoredBox(color: ColorName.grayF0),
              ),
            if (status == 'processing')
              ColoredBox(
                color: Colors.black.withValues(alpha: 0.35),
                child: const Center(
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  ),
                ),
              ),
            if (status == 'failed')
              ColoredBox(
                color: Colors.black.withValues(alpha: 0.45),
                child: const Center(child: Icon(Icons.error_outline_rounded, color: Colors.white)),
              ),
          ],
        ),
      ),
    ),
  );
}
