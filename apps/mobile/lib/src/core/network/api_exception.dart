import 'package:dio/dio.dart';

/// Lỗi chuẩn từ gateway: { error: { code, message, requestId } }
class ApiException implements Exception {
  const ApiException(this.code, this.message, {this.status});

  final String code;
  final String message;
  final int? status;

  factory ApiException.fromDio(DioException e) {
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
