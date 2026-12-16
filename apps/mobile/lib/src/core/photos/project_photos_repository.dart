import 'package:dio/dio.dart' show CancelToken;

import '../network/api_client.dart';
import '../result/result.dart';

/// Ảnh đã lưu (Cloudinary qua gateway, ADR-0007) gắn vào bản ghi: tiến độ, lỗi nghiệm thu…
class AttachedPhoto {
  const AttachedPhoto({required this.id, required this.thumbUrl, this.url});
  final String id;
  final String thumbUrl;

  /// Ảnh gốc, URL ký hết hạn sau 1 giờ (null khi vừa tải lên).
  final String? url;

  factory AttachedPhoto.fromJson(Map<String, dynamic> j) =>
      AttachedPhoto(id: j['id'] as String, thumbUrl: j['thumbUrl'] as String, url: j['url'] as String?);

  static List<AttachedPhoto> listFrom(Object? j) =>
      [for (final p in (j as List?) ?? const []) AttachedPhoto.fromJson(p as Map<String, dynamic>)];

  static AttachedPhoto? maybe(Object? j) => j is Map<String, dynamic> ? AttachedPhoto.fromJson(j) : null;
}

/// Tải 1 ảnh vào dự án (POST /v1/projects/{id}/photos). [kind]: progress (thợ), handover (thợ + khách)…
class ProjectPhotosRepository {
  ProjectPhotosRepository(this._api);
  final ApiClient _api;

  Future<Result<AttachedPhoto>> upload(
    String projectId, {
    required String kind,
    required List<int> bytes,
    required String filename,
    String? roomId,
    void Function(double fraction)? onProgress,
    CancelToken? cancelToken,
  }) =>
      _api.upload(
        '/v1/projects/$projectId/photos',
        fields: {'kind': kind, 'roomId': ?roomId},
        files: [(bytes, filename)],
        onProgress: onProgress,
        cancelToken: cancelToken,
        parse: (j) => AttachedPhoto.fromJson((j['items'] as List).first as Map<String, dynamic>),
      );
}
