import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

/// Khối xám bo tròn trong khung chờ shimmer (app cũ: _ShimmerPlaceholder).
class ShimmerBox extends StatelessWidget {
  const ShimmerBox({super.key, required this.height, required this.width, this.isCircle = false});

  final double height;
  final double width;
  final bool isCircle;

  @override
  Widget build(BuildContext context) => Container(
        height: height,
        width: width,
        decoration: BoxDecoration(
          color: Colors.white,
          shape: isCircle ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: isCircle ? null : BorderRadius.circular(30.r),
        ),
      );
}
