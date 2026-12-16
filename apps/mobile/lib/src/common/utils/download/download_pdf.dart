import 'package:flutter/material.dart';

import '../../../core/di/injector.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/result/result.dart';
import '../../task/background_tasks.dart';
import 'save_file.dart';

/// Tải PDF từ gateway (E6, H2) rồi lưu, chạy như tác vụ nền: thanh tiến trình trên cùng + báo xong / lỗi + Thử lại.
/// [context] giữ để tương thích chỗ gọi cũ (thông báo đi qua TaskFeedback).
Future<void> downloadPdf(BuildContext context, String path, String filename) async {
  await getIt<BackgroundTasks>().run<String>(
    'Tạo $filename',
    (onProgress) async {
      final r = await getIt<ApiClient>().getBytes(path, onProgress: onProgress);
      return switch (r) {
        Ok(:final value) => switch (await saveBytes(value, filename, 'application/pdf')) {
            null => Ok(filename),
            final err => Err(ApiException('SAVE_FAILED', err)),
          },
        Err(:final error) => Err(error),
      };
    },
    success: (f) => 'Đã tải $f',
  );
}
