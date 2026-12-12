import 'package:flutter/material.dart';

import '../di/injector.dart';
import '../network/api_client.dart';
import 'save_file.dart';

/// Tải PDF từ gateway (E6, H2) rồi lưu; báo lỗi bằng SnackBar.
Future<void> downloadPdf(BuildContext context, String path, String filename) async {
  final messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(SnackBar(content: Text('Đang tạo $filename…')));
  final r = await getIt<ApiClient>().getBytes(path);
  final err = await r.when(
    ok: (bytes) => saveBytes(bytes, filename, 'application/pdf'),
    err: (e) async => e.message,
  );
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(err ?? 'Đã tải $filename')));
}
