import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../gen/colors.gen.dart';

/// E7 [5]: ảnh trong tin, có thể đang tải từ bộ nhớ máy.
class ChatImageItem {
  const ChatImageItem({this.url, this.bytes, this.width, this.height, this.progress});
  final String? url;
  final Uint8List? bytes;
  final int? width;
  final int? height;
  final double? progress;
}

class ChatImageGrid extends StatelessWidget {
  const ChatImageGrid({super.key, required this.images, required this.onTap});
  final List<ChatImageItem> images;
  final ValueChanged<int> onTap;

  Widget _image(ChatImageItem item) {
    Widget fallback() => const ColoredBox(color: ColorName.grayF3, child: Center(child: Icon(Icons.image_outlined)));
    if (item.bytes != null) return Image.memory(item.bytes!, fit: BoxFit.cover, errorBuilder: (_, _, _) => fallback());
    if (item.url == null) return fallback();
    return Image.network(
      item.url!, fit: BoxFit.cover,
      errorBuilder: (_, _, _) => fallback(),
      loadingBuilder: (_, child, progress) => progress == null ? child : const ColoredBox(
        color: ColorName.grayF3, child: Center(child: CircularProgressIndicator()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (images.isEmpty) return const SizedBox.shrink();
    Widget tile(int i) => ClipRRect(
      borderRadius: BorderRadius.circular(14.r),
      child: GestureDetector(
        onTap: () => onTap(i),
        child: Stack(
          fit: StackFit.expand,
          children: [
            _image(images[i]),
            if (images[i].progress case final p?)
              ColoredBox(
                color: Colors.black.withValues(alpha: 0.3),
                child: Center(child: CircularProgressIndicator(value: p.clamp(0.0, 1.0))),
              ),
            if (i == 5 && images.length > 6)
              ColoredBox(
                color: Colors.black54,
                child: Center(child: Text('+${images.length - 6}', style: const TextStyle(color: Colors.white, fontSize: 20))),
              ),
          ],
        ),
      ),
    );
    if (images.length == 1) {
      final item = images.first;
      final ratio = item.width != null && item.height != null && item.height! > 0
          ? (item.width! / item.height!).clamp(0.5, 2.0) : 1.0;
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 220),
        child: AspectRatio(aspectRatio: ratio, child: tile(0)),
      );
    }
    return LayoutBuilder(builder: (_, constraints) {
      final columns = images.length == 2 ? 2 : 3;
      const gap = 4.0;
      final side = (constraints.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap, runSpacing: gap,
        children: [
          for (var i = 0; i < images.length && i < 6; i++) SizedBox(width: side, height: side, child: tile(i)),
        ],
      );
    });
  }
}

class ChatImageViewer extends StatefulWidget {
  const ChatImageViewer({super.key, required this.urls, required this.initial});
  final List<String> urls;
  final int initial;

  static Future<void> open(BuildContext context, List<String> urls, int initial) {
    if (urls.isEmpty || initial < 0 || initial >= urls.length) return Future.value();
    return Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ChatImageViewer(urls: urls, initial: initial),
    ));
  }

  @override
  State<ChatImageViewer> createState() => _ChatImageViewerState();
}

class _ChatImageViewerState extends State<ChatImageViewer> {
  late int _index = widget.initial;
  late final _pages = PageController(initialPage: _index);
  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black, foregroundColor: Colors.white,
      leading: IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.of(context).pop()),
      title: Text('${_index + 1}/${widget.urls.length}'),
    ),
    body: PageView.builder(
      controller: _pages, itemCount: widget.urls.length, onPageChanged: (i) => setState(() => _index = i),
      itemBuilder: (_, i) => InteractiveViewer(
        child: Center(child: Image.network(widget.urls[i], errorBuilder: (_, _, _) => const Icon(Icons.broken_image, color: Colors.white))),
      ),
    ),
  );
}
