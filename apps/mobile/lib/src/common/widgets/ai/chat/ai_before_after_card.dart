import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../gen/colors.gen.dart';
import '../../app_text.dart';
import 'ai_result_card.dart';

/// C5 [5]: thẻ so sánh dùng chung. Khách chỉ nhận ảnh và chú thích.
class AiBeforeAfterCard extends StatelessWidget {
  const AiBeforeAfterCard({
    super.key,
    required this.before,
    this.after,
    this.caption = '',
    this.generating = false,
    this.editing = false,
    this.error,
    this.onRetry,
    this.onRedraw,
    this.onOptions,
    this.actions,
  });

  final String? before;
  final String? after;
  final String caption;
  final bool generating;
  final bool editing;
  final String? error;
  final VoidCallback? onRetry;
  final VoidCallback? onRedraw;
  final VoidCallback? onOptions;
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final failure = error;
    final status = editing ? 'Đang chỉnh ảnh…' : 'Đang vẽ lại phòng…';
    final colors = Theme.of(context).colorScheme;
    return AiResultCard(
      title: generating
          ? status
          : failure != null
          ? 'Chưa tạo được ảnh'
          : 'Ảnh trước và sau',
      icon: failure != null ? Icons.error_outline : Icons.auto_awesome,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10.h,
        children: [
          if (failure != null)
            Container(
              decoration: BoxDecoration(
                color: colors.errorContainer.withValues(alpha: .55),
                borderRadius: BorderRadius.circular(12.r),
              ),
              padding: EdgeInsets.all(12.w),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppText(failure, textColor: colors.onErrorContainer, textAlign: TextAlign.left),
                  if (onRetry != null)
                    TextButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('Thử lại')),
                ],
              ),
            )
          else ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(12.r),
              child: generating ? _RenderingPhoto(url: before) : _Compare(before: before, after: after),
            ),
            if (generating || caption.isNotEmpty)
              AppText(
                generating ? 'Thường mất 30–60 giây. Bạn có thể rời màn hình này.' : caption,
                fontSize: 13,
                height: 1.4,
                textColor: ColorName.gray55,
                textAlign: TextAlign.left,
              ),
          ],
          if (onRedraw != null || onOptions != null)
            Wrap(
              spacing: 6.w,
              runSpacing: 4.h,
              children: [
                if (onRedraw != null)
                  OutlinedButton.icon(
                    onPressed: onRedraw,
                    icon: Icon(Icons.replay, size: 17.sp),
                    label: const Text('Vẽ lại'),
                  ),
                if (onOptions != null)
                  TextButton.icon(
                    onPressed: onOptions,
                    icon: Icon(Icons.tune, size: 17.sp),
                    label: const Text('Đổi tuỳ chọn'),
                  ),
              ],
            ),
          ?actions,
        ],
      ),
    );
  }
}

Widget _photo(String? url) {
  final missing = Center(
    child: Icon(Icons.broken_image_outlined, color: ColorName.gray99, size: 32.sp),
  );
  return url == null
      ? missing
      : Image.network(url, fit: BoxFit.contain, gaplessPlayback: true, errorBuilder: (_, _, _) => missing);
}

/// C5 [5]: hai lớp ảnh luôn cùng khung, kéo chỉ thay vùng nhìn thấy của ảnh sau.
class _Compare extends StatefulWidget {
  const _Compare({required this.before, required this.after, this.fullscreen = false, this.initial = .5});
  final String? before;
  final String? after;
  final bool fullscreen;
  final double initial;

  @override
  State<_Compare> createState() => _CompareState();
}

class _CompareState extends State<_Compare> {
  late double split = widget.initial;

  void _move(double value) => setState(() => split = value.clamp(0.0, 1.0));

  void _open() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => Scaffold(
          backgroundColor: ColorName.black,
          appBar: AppBar(
            title: const Text('Ảnh trước và sau'),
            backgroundColor: ColorName.black,
            foregroundColor: ColorName.white,
          ),
          body: SafeArea(
            child: _Compare(before: widget.before, after: widget.after, fullscreen: true, initial: split),
          ),
        ),
      ),
    );
  }

  Widget _label(String label) => Container(
    padding: EdgeInsets.symmetric(horizontal: 9.w, vertical: 4.h),
    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20.r)),
    child: AppText(label, fontSize: 12, fontWeight: FontWeight.w600, textColor: ColorName.white),
  );

  @override
  Widget build(BuildContext context) {
    final compare = widget.before != null && widget.after != null;
    final panel = LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final radius = 17.r;
        return Semantics(
          label: 'So sánh ảnh, bên trái là ảnh sau, bên phải là ảnh trước',
          value: compare ? '${(split * 100).round()}%' : null,
          increasedValue: compare ? '${(split * 100 + 10).round().clamp(0, 100)}%' : null,
          decreasedValue: compare ? '${(split * 100 - 10).round().clamp(0, 100)}%' : null,
          onIncrease: compare ? () => _move(split + .1) : null,
          onDecrease: compare ? () => _move(split - .1) : null,
          child: GestureDetector(
            key: Key(widget.fullscreen ? 'compare-fullscreen' : 'compare-slider'),
            behavior: HitTestBehavior.opaque,
            onTap: widget.fullscreen ? null : _open,
            onHorizontalDragUpdate: compare ? (d) => _move(d.localPosition.dx / width) : null,
            child: ColoredBox(
              color: widget.fullscreen ? ColorName.black : ColorName.grayF3,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _photo(widget.before ?? widget.after),
                  if (compare) ...[
                    ClipRect(clipper: _SplitClipper(split), child: _photo(widget.after)),
                    Positioned(left: 10.w, top: 10.h, child: _label('Sau')),
                    Positioned(right: 10.w, top: 10.h, child: _label('Trước')),
                    Positioned(
                      left: width * split - 1,
                      top: 0,
                      bottom: 0,
                      width: 2,
                      child: const ColoredBox(color: Colors.white),
                    ),
                    Positioned(
                      left: (width * split - radius).clamp(0.0, (width - radius * 2).clamp(0.0, width)),
                      top: box.maxHeight / 2 - radius,
                      child: Material(
                        color: ColorName.white,
                        elevation: 3,
                        shape: const CircleBorder(),
                        child: SizedBox.square(
                          dimension: 2 * radius,
                          child: Icon(Icons.swap_horiz_rounded, color: ColorName.primary, size: 22.sp),
                        ),
                      ),
                    ),
                  ],
                  if (!widget.fullscreen)
                    const Positioned(
                      right: 8,
                      bottom: 8,
                      child: CircleAvatar(
                        radius: 15,
                        backgroundColor: Colors.black54,
                        child: Icon(Icons.fullscreen, color: Colors.white, size: 21),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
    return widget.fullscreen ? panel : AspectRatio(aspectRatio: 4 / 3, child: panel);
  }
}

class _SplitClipper extends CustomClipper<Rect> {
  const _SplitClipper(this.split);
  final double split;
  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * split, size.height);
  @override
  bool shouldReclip(_SplitClipper old) => old.split != split;
}

/// C5 [5]: làm mờ ảnh gốc và nhấp nháy nhẹ khi công việc đang chạy trên gateway.
class _RenderingPhoto extends StatefulWidget {
  const _RenderingPhoto({required this.url});
  final String? url;

  @override
  State<_RenderingPhoto> createState() => _RenderingPhotoState();
}

class _RenderingPhotoState extends State<_RenderingPhoto> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
    lowerBound: .35,
    value: 1,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.value = 1;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 4 / 3,
    child: Stack(
      fit: StackFit.expand,
      children: [
        ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: 5, sigmaY: 5), child: _photo(widget.url)),
        const ColoredBox(color: Colors.black38),
        Center(
          child: FadeTransition(
            opacity: _pulse,
            child: Icon(Icons.auto_awesome, color: ColorName.white, size: 48.sp),
          ),
        ),
      ],
    ),
  );
}
