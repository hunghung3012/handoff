import '../network/api_client.dart';
import '../result/result.dart';
import 'geo_point.dart';

/// Dò địa chỉ ↔ toạ độ qua gateway (/v1/geo/*). Token và giới hạn tần suất nằm ở server.
class GeocodingRepository {
  GeocodingRepository(this._api);
  final ApiClient _api;

  /// Toạ độ → địa chỉ gần nhất (null nếu không có). source = map.
  Future<Result<Place?>> reverse(GeoPoint p) => _api.get(
        '/v1/geo/reverse?lat=${p.lat}&lng=${p.lng}',
        (j) => switch ((j as Map<String, dynamic>)['place']) {
          final Map<String, dynamic> x => Place.fromJson(x, fallback: PlaceSource.map),
          _ => null,
        },
      );

  /// Tìm địa chỉ, ưu tiên gần [near]. source = search.
  Future<Result<List<Place>>> search(String q, {GeoPoint? near, int limit = 5}) => _api.get(
        '/v1/geo/search?q=${Uri.encodeQueryComponent(q)}&limit=$limit${near == null ? '' : '&lat=${near.lat}&lng=${near.lng}'}',
        (j) => [for (final x in (j as Map<String, dynamic>)['items'] as List) Place.fromJson(x as Map<String, dynamic>)],
      );
}
