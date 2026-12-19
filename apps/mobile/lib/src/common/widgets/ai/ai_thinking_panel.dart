import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:shimmer/shimmer.dart' as sh;

import '../app_text.dart';

/// C5 [5]: khung "Đang suy nghĩ…" chạy chữ suy nghĩ của model (model nào có).
/// Thu gọn (mặc định): 2 dòng cuối, nghiêng, mờ, mép trên mờ dần. Mở: cuộn tối đa 160 px, tự xuống cuối khi có chữ mới.
/// Xong ([seconds] khác null): "Đã suy nghĩ N giây", tự thu gọn, bấm để xem lại. [text] rỗng → không hiện gì.
class AiThinkingPanel extends StatefulWidget {
  const AiThinkingPanel({super.key, required this.text, this.seconds});
  final String text;

  /// Số giây đã nghĩ khi xong; null = đang nghĩ.
  final int? seconds;

  @override
  State<AiThinkingPanel> createState() => _AiThinkingPanelState();
}

class _AiThinkingPanelState extends State<AiThinkingPanel> {
  bool _open = false;
  final _scroll = ScrollController();

  bool get _running => widget.seconds == null;

  @override
  void didUpdateWidget(AiThinkingPanel old) {
    super.didUpdateWidget(old);
    if (old.seconds == null && widget.seconds != null) _open = false;
    if (_open && widget.text != old.text) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.text.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final title = _running ? 'Đang suy nghĩ…' : 'Đã suy nghĩ ${widget.seconds} giây';
    final label = AppText(
      title,
      fontSize: 13,
      fontWeight: FontWeight.w500,
      textColor: scheme.onSurfaceVariant,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final body = TextStyle(
      fontSize: 12.sp,
      height: 1.4,
      fontStyle: FontStyle.italic,
      color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
    );
    return Container(
      key: const Key('ai-thinking'),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(color: scheme.outlineVariant, width: 0.6),
      ),
      padding: EdgeInsets.fromLTRB(10.w, 6.h, 6.w, 8.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            key: const Key('ai-thinking-toggle'),
            onTap: () => setState(() => _open = !_open),
            child: Row(
              children: [
                Icon(Icons.auto_awesome, size: 14.sp, color: scheme.primary),
                SizedBox(width: 6.w),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _running
                        ? sh.Shimmer.fromColors(
                            baseColor: scheme.onSurfaceVariant,
                            highlightColor: scheme.surfaceContainerLow,
                            period: const Duration(milliseconds: 1600),
                            child: label,
                          )
                        : label,
                  ),
                ),
                Icon(_open ? Icons.expand_less : Icons.expand_more, size: 18.sp, color: scheme.outline),
              ],
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topLeft,
            child: _open
                ? ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: 160.h),
                    child: SingleChildScrollView(
                      controller: _scroll,
                      padding: EdgeInsets.only(top: 6.h),
                      child: Text(widget.text, key: const Key('ai-thinking-full'), style: body),
                    ),
                  )
                : _running
                ? Padding(
                    padding: EdgeInsets.only(top: 4.h),
                    child: ShaderMask(
                      shaderCallback: (r) => const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Colors.black],
                        stops: [0, 0.45],
                      ).createShader(r),
                      blendMode: BlendMode.dstIn,
                      child: Text(
                        _tail(widget.text),
                        key: const Key('ai-thinking-tail'),
                        style: body,
                        maxLines: 2,
                        overflow: TextOverflow.clip,
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  /// ~2 dòng cuối: cắt bớt phần đầu để Text maxLines 2 luôn hiện chữ mới nhất.
  static String _tail(String s) {
    final t = s.trim().replaceAll(RegExp(r'\s+'), ' ');
    return t.length <= 140 ? t : '…${t.substring(t.length - 140)}';
  }
}
