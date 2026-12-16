import 'package:flutter/material.dart';

/// So sánh trước/sau: 2 ảnh CÙNG khung chồng lên nhau, kéo vạch dọc để xem phần trước (trái) / sau (phải).
/// Dùng cho xem trước vật liệu (C3); dùng được cho mọi cặp ảnh cùng kích thước (vd. ảnh tiến độ).
class BeforeAfterSlider extends StatefulWidget {
  const BeforeAfterSlider({
    super.key,
    required this.before,
    required this.after,
    this.aspectRatio,
    this.initial = 0.5,
    this.beforeLabel = 'Trước',
    this.afterLabel = 'Sau',
  });

  final Widget before;
  final Widget after;

  /// Rộng / cao của ảnh. null = theo khung cha.
  final double? aspectRatio;
  final double initial;
  final String beforeLabel;
  final String afterLabel;

  @override
  State<BeforeAfterSlider> createState() => BeforeAfterSliderState();
}

class BeforeAfterSliderState extends State<BeforeAfterSlider> {
  late double _split = widget.initial.clamp(0.0, 1.0);

  /// Vị trí vạch chia, 0 = toàn ảnh sau, 1 = toàn ảnh trước.
  double get split => _split;

  @override
  Widget build(BuildContext context) {
    final content = LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        void move(double dx) => setState(() => _split = (dx / w).clamp(0.0, 1.0));
        return GestureDetector(
          key: const Key('before-after'),
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: (d) => move(d.localPosition.dx),
          onTapDown: (d) => move(d.localPosition.dx),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(child: widget.after),
              Positioned.fill(
                child: ClipRect(clipper: _LeftClipper(_split), child: widget.before),
              ),
              Positioned(
                left: (w * _split - 1).clamp(0.0, w - 2),
                top: 0,
                bottom: 0,
                child: Container(width: 2, color: Colors.white),
              ),
              Positioned(
                left: (w * _split - 16).clamp(0.0, w - 32),
                top: 0,
                bottom: 0,
                child: const Center(
                  child: CircleAvatar(
                    radius: 16,
                    backgroundColor: Colors.white,
                    child: Icon(Icons.compare_arrows, size: 18, color: Colors.black87),
                  ),
                ),
              ),
              Positioned(left: 8, top: 8, child: _Tag(widget.beforeLabel)),
              Positioned(right: 8, top: 8, child: _Tag(widget.afterLabel)),
            ],
          ),
        );
      },
    );
    final ar = widget.aspectRatio;
    return ar == null ? content : AspectRatio(aspectRatio: ar, child: content);
  }
}

class _LeftClipper extends CustomClipper<Rect> {
  _LeftClipper(this.split);
  final double split;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * split, size.height);

  @override
  bool shouldReclip(_LeftClipper old) => old.split != split;
}

class _Tag extends StatelessWidget {
  const _Tag(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(4)),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 12)),
    ),
  );
}
