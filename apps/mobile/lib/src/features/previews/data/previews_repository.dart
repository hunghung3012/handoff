import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/result/result.dart';
import '../domain/preview.dart';

/// C3: xem trước vật liệu. Gateway gọi vision (job nền), ảnh trước/sau lưu Cloudinary.
class PreviewsRepository {
  PreviewsRepository(this._api);
  final ApiClient _api;

  Future<Result<List<TextureSample>>> textures() => _api.get(
        '/v1/retexture/textures',
        (j) => [for (final t in j['items'] as List) TextureSample.fromJson(t as Map<String, dynamic>)],
      );

  Future<Result<List<Preview>>> list(String projectId, {String? roomId}) => _api.get(
        '/v1/projects/$projectId/previews${roomId == null ? '' : '?roomId=$roomId'}',
        (j) => [for (final p in j['items'] as List) Preview.fromJson(p as Map<String, dynamic>)],
      );

  /// Trả ngay bản ghi processing (202).
  Future<Result<Preview>> create(String projectId, {required String photoId, required Map<String, String> surfaces}) =>
      _api.post(
        '/v1/projects/$projectId/previews',
        {'photoId': photoId, 'surfaces': surfaces},
        (j) => Preview.fromJson(j as Map<String, dynamic>),
      );

  Future<Result<Preview>> get(String id) =>
      _api.get('/v1/previews/$id', (j) => Preview.fromJson(j as Map<String, dynamic>));

  /// Chờ job xong (ảnh đã đo: vài giây; ảnh mới: MoGe CPU ~1 phút). Lỗi / quá giờ → Err có thông điệp.
  Future<Result<Preview>> waitDone(
    String id, {
    Duration every = const Duration(seconds: 2),
    Duration timeout = const Duration(minutes: 5),
  }) async {
    final until = DateTime.now().add(timeout);
    while (true) {
      final r = await get(id);
      switch (r) {
        case Err():
          return r;
        case Ok(:final value) when value.status == 'failed':
          return Err(ApiException('PREVIEW_FAILED', value.error ?? 'Không dán được vật liệu lên ảnh'));
        case Ok(:final value) when !value.isProcessing:
          return r;
        case Ok():
          if (DateTime.now().isAfter(until)) {
            return const Err(ApiException('PREVIEW_TIMEOUT', 'Quá 5 phút chưa xong, mở lại sau để xem'));
          }
          await Future<void>.delayed(every);
      }
    }
  }
}
