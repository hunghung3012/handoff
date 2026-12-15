import 'package:flutter/material.dart';

/// Hiệu ứng ánh sáng chạy qua khối xám (shimmer) cho khung chờ.
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child});
  final Widget child;
  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).colorScheme.surfaceContainerHighest;
    final hi = Theme.of(context).colorScheme.surface;
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (_, child) => ShaderMask(
        blendMode: BlendMode.srcATop,
        shaderCallback: (r) => LinearGradient(
          colors: [base, hi, base],
          stops: const [0.25, 0.5, 0.75],
          begin: Alignment(-2 + 3 * _c.value, 0),
          end: Alignment(-1 + 3 * _c.value, 0),
        ).createShader(r),
        child: child,
      ),
    );
  }
}

/// Khối xám bo góc (1 dòng chữ, ảnh nhỏ…).
class Bone extends StatelessWidget {
  const Bone({super.key, this.width, this.height = 12, this.radius = 6});
  final double? width;
  final double height;
  final double radius;
  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(radius),
        ),
      );
}

/// Khung chờ dạng danh sách, khớp bố cục thật của màn:
/// - [SkeletonList.tiles]: dòng ListTile (icon + 2 dòng chữ + nút bên phải) — danh sách dự án, khách, lời mời.
/// - [SkeletonList.cards]: thẻ có tiêu đề + [lines] dòng (+ hàng ảnh nhỏ) — khu vực, hạng mục, báo giá, đợt thanh toán.
class SkeletonList extends StatelessWidget {
  const SkeletonList.tiles({super.key, this.count = 6})
      : _cards = false,
        lines = 1,
        thumbs = false;
  const SkeletonList.cards({super.key, this.count = 3, this.lines = 3, this.thumbs = false}) : _cards = true;

  final int count;
  final int lines;
  final bool thumbs;
  final bool _cards;

  @override
  Widget build(BuildContext context) => Shimmer(
        child: ListView(
          key: const Key('skeleton'),
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12),
          children: [for (var i = 0; i < count; i++) _cards ? _card(i) : _tile(i)],
        ),
      );

  Widget _tile(int i) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(children: [
          const Bone(width: 28, height: 28, radius: 6),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Bone(width: 140.0 + (i % 3) * 40, height: 14),
              const SizedBox(height: 6),
              Bone(width: 90.0 + (i % 2) * 50, height: 10),
            ]),
          ),
          const Bone(width: 64, height: 26, radius: 13),
        ]),
      );

  Widget _card(int i) => Card(
        elevation: 0,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Bone(width: 120.0 + (i % 2) * 60, height: 16),
            const SizedBox(height: 10),
            if (thumbs) ...[
              const Row(children: [
                Bone(width: 56, height: 56, radius: 8),
                SizedBox(width: 6),
                Bone(width: 56, height: 56, radius: 8),
              ]),
              const SizedBox(height: 10),
            ],
            for (var l = 0; l < lines; l++) ...[
              Bone(width: l.isEven ? double.infinity : 180, height: 10),
              const SizedBox(height: 8),
            ],
          ]),
        ),
      );
}
