import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../gen/colors.gen.dart';
import '../../extension/theme_context_x.dart';

/// C5 [5]: chữ của bubble AI đang chạy dần; cuối có con trỏ `▍` nhấp nháy 500 ms khi [streaming].
/// Hỗ trợ đoạn **in đậm** (`**…**`).
class AiStreamingText extends StatefulWidget {
  const AiStreamingText({super.key, required this.text, this.streaming = true, this.color, this.fontSize = 14});
  final String text;
  final bool streaming;
  final Color? color;
  final double fontSize;

  @override
  State<AiStreamingText> createState() => _AiStreamingTextState();
}

class _AiStreamingTextState extends State<AiStreamingText> {
  Timer? _blink;
  bool _on = true;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(AiStreamingText old) {
    super.didUpdateWidget(old);
    if (old.streaming != widget.streaming) _sync();
  }

  void _sync() {
    _blink?.cancel();
    _blink = widget.streaming
        ? Timer.periodic(const Duration(milliseconds: 500), (_) => setState(() => _on = !_on))
        : null;
  }

  @override
  void dispose() {
    _blink?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Cùng kiểu chữ với tin AI thật (AppText: Roboto w400) để khi thay không đổi độ đậm.
    final style = context.textTheme.regular.copyWith(
      fontSize: widget.fontSize.sp,
      fontWeight: FontWeight.w400,
      height: 1.35,
      color: widget.color ?? ColorName.black07,
    );
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          ...boldSpans(widget.text),
          if (widget.streaming)
            TextSpan(
              text: '▍',
              style: TextStyle(color: (widget.color ?? ColorName.black07).withValues(alpha: _on ? 0.8 : 0)),
            ),
        ],
      ),
      key: const Key('ai-streaming-text'),
    );
  }
}

/// `a **b** c` → [a, b (đậm), c]. Dấu `**` chưa đóng (đang chạy dần) vẫn in đậm phần đã có.
List<TextSpan> boldSpans(String text) {
  final parts = text.split('**');
  return [
    for (final (i, p) in parts.indexed)
      if (p.isNotEmpty)
        TextSpan(
          text: p,
          style: i.isOdd ? const TextStyle(fontWeight: FontWeight.w700) : null,
        ),
  ];
}
