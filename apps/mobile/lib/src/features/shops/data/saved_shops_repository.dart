import '../../../core/network/api_client.dart';
import '../../../core/result/result.dart';
import '../domain/shop.dart';

/// C7 "Đại lý đã lưu" của thợ (/v1/me/saved-shops). Lưu bản chụp cửa hàng, không gọi Serper.
class SavedShopsRepository {
  SavedShopsRepository(this._api);
  final ApiClient _api;

  /// Mới lưu lên đầu.
  Future<Result<List<SavedShop>>> list() => _api.get(
    '/v1/me/saved-shops',
    (j) => [
      for (final x in (j as Map<String, dynamic>)['items'] as List)
        SavedShop.fromJson(x as Map<String, dynamic>),
    ],
  );

  /// Lưu (lưu lại cùng tiệm = cập nhật bản chụp, giữ ghi chú).
  Future<Result<SavedShop>> save(Shop shop) => _api.post(
    '/v1/me/saved-shops',
    shop.toSaveJson(),
    (j) => SavedShop.fromJson(j as Map<String, dynamic>),
  );

  Future<Result<SavedShop>> updateNote(String id, String note) => _api.patch(
    '/v1/me/saved-shops/$id',
    {'note': note},
    (j) => SavedShop.fromJson(j as Map<String, dynamic>),
  );

  Future<Result<void>> remove(String id) =>
      _api.delete('/v1/me/saved-shops/$id');
}
