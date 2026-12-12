import 'dart:typed_data';

/// Nền tảng chưa hỗ trợ: trả thông báo lỗi (null = thành công).
Future<String?> saveBytes(Uint8List bytes, String filename, String mime) async =>
    'Tải file mới hỗ trợ trên web. Bản mobile sẽ thêm khi làm phần chia sẻ file.';
