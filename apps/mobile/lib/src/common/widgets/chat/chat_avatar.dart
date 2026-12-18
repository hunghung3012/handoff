import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../gen/colors.gen.dart';

/// E7 [5]: ảnh đại diện bằng chữ cái đầu hoặc biểu tượng.
class ChatAvatar extends StatelessWidget {
  const ChatAvatar.initial(String name, {super.key, this.size = 32}) : _name = name, _icon = null;
  const ChatAvatar.icon(IconData icon, {super.key, this.size = 32}) : _icon = icon, _name = null;
  final String? _name;
  final IconData? _icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final name = _name?.trim() ?? '';
    return Container(
      width: size.w,
      height: size.w,
      decoration: BoxDecoration(color: ColorName.primary.withValues(alpha: 0.12), shape: BoxShape.circle),
      child: Center(
        child: _icon != null
            ? Icon(_icon, size: (size * 0.533).sp, color: ColorName.primary)
            : Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(),
                style: TextStyle(color: ColorName.primary, fontSize: (size * 0.43).sp, fontWeight: FontWeight.w700)),
      ),
    );
  }
}
