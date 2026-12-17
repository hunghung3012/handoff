import '../../../core/network/api_client.dart';
import '../../../core/result/result.dart';
import '../domain/room_condition.dart';

/// B6: tình trạng khu vực. Ảnh tải lên trước như ảnh khảo sát (ProjectPhotosRepository, kind survey),
/// rồi gửi id ảnh để gateway đánh giá nền (hàng đợi vision). App hỏi lại để thấy % và lỗi hiện dần.
class RoomConditionsRepository {
  RoomConditionsRepository(this._api);
  final ApiClient _api;

  static RoomCondition _parse(dynamic j) => RoomCondition.fromJson(j as Map<String, dynamic>);

  /// Các khu vực đã có ảnh tình trạng (thẻ ngoài tab Dự toán).
  Future<Result<List<RoomCondition>>> list(String projectId) =>
      _api.get('/v1/projects/$projectId/room-conditions', (j) => [for (final x in j['items'] as List) _parse(x)]);

  Future<Result<RoomCondition>> get(String projectId, String roomId) =>
      _api.get('/v1/projects/$projectId/rooms/$roomId/condition', _parse);

  Future<Result<RoomCondition>> addPhotos(String projectId, String roomId, List<String> photoIds) =>
      _api.post('/v1/projects/$projectId/rooms/$roomId/condition/photos', {'photoIds': photoIds}, _parse);

  Future<Result<RoomCondition>> setFinding(String projectId, String roomId, String label, {required bool checked}) =>
      _api.patch('/v1/projects/$projectId/rooms/$roomId/condition/findings', {
        'label': label,
        'checked': checked,
      }, _parse);

  Future<Result<RoomCondition>> confirm(String projectId, String roomId) =>
      _api.post('/v1/projects/$projectId/rooms/$roomId/condition/confirm', null, _parse);

  Future<Result<RoomCondition>> retry(String conditionPhotoId) =>
      _api.post('/v1/room-condition-photos/$conditionPhotoId/retry', null, _parse);

  Future<Result<RoomCondition>> remove(String conditionPhotoId) =>
      _api.post('/v1/room-condition-photos/$conditionPhotoId/remove', null, _parse);
}
