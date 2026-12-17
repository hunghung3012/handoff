import '../../../core/maps/maps.dart';
import '../../../core/network/api_client.dart';
import '../../../core/result/result.dart';
import '../domain/shop.dart';

/// C7 tìm cửa hàng vật tư qua gateway (/v1/shops/*). Key Serper nằm ở server.
class ShopsRepository {
  ShopsRepository(this._api);
  final ApiClient _api;

  Future<Result<List<ShopKeyword>>> keywords() => _api.get(
        '/v1/shops/keywords',
        (j) => [for (final x in (j as Map<String, dynamic>)['items'] as List) ShopKeyword.fromJson(x as Map<String, dynamic>)],
      );

  /// [keywordIds] = id từ khoá đang tick; [extra] = từ khoá tự gõ thêm.
  /// GET (chỉ đọc): keywords phân cách dấu phẩy, mỗi từ gõ thêm 1 tham số `extra`.
  Future<Result<ShopSearchResult>> search(GeoPoint center, {List<String> keywordIds = const [], List<String> extra = const []}) =>
      _api.get(
        searchPath(center, keywordIds: keywordIds, extra: extra),
        (j) => ShopSearchResult.fromJson(j as Map<String, dynamic>),
      );

  static String searchPath(GeoPoint center, {List<String> keywordIds = const [], List<String> extra = const []}) => Uri(
        path: '/v1/shops/search',
        queryParameters: {
          'lat': '${center.lat}',
          'lng': '${center.lng}',
          if (keywordIds.isNotEmpty) 'keywords': keywordIds.join(','),
          if (extra.isNotEmpty) 'extra': extra,
        },
      ).toString();
}
