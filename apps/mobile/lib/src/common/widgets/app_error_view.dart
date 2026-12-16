import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Thay ô lỗi mặc định (bản release: ô xám trống; debug: màn đỏ) khi 1 widget dựng lỗi:
/// thông báo dễ hiểu + chi tiết (debug) để phần còn lại của màn vẫn dùng được, không trắng trang.
/// Gắn 1 lần ở main(): `ErrorWidget.builder = AppErrorView.builder;`
class AppErrorView extends StatelessWidget {
  const AppErrorView({super.key, required this.details});
  final FlutterErrorDetails details;

  static Widget builder(FlutterErrorDetails d) => AppErrorView(details: d);

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xFFFFF3E0),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, color: Color(0xFFE65100)),
          const SizedBox(height: 6),
          const Text(
            'Phần này hiển thị lỗi. Kéo xuống để tải lại, hoặc quay lại rồi mở lại màn hình.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Color(0xFF5D4037)),
          ),
          if (kDebugMode)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                details.exceptionAsString(),
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11),
              ),
            ),
        ],
      ),
    ),
  );
}
