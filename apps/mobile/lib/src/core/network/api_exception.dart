import 'package:dio/dio.dart';

/// Lỗi chuẩn từ gateway: { error: { code, message, requestId } }
class ApiException implements Exception {
  const ApiException(this.code, this.message, {this.status});

  /// Mã khi người dùng huỷ request (vd. huỷ tải ảnh).
  static const cancelled = 'CANCELLED';

  final String code;
  final String message;
  final int? status;

  factory ApiException.fromDio(DioException e) {
    if (e.type == DioExceptionType.cancel) return const ApiException(cancelled, 'Đã huỷ');
    final data = e.response?.data;
    if (data is Map && data['error'] is Map) {
      final err = data['error'] as Map;
      return ApiException('${err['code']}', '${err['message']}', status: e.response?.statusCode);
    }
    return ApiException('NETWORK', 'Không kết nối được gateway (${e.message})');
  }

  @override
  String toString() => '$code: $message';
}
