import '../../core/config/app_config.dart';

/// Nguồn ảnh nền bản đồ. Đổi nhà cung cấp = thêm 1 lớp, không sửa màn hình.
abstract class MapTiles {
  String get urlTemplate;
  String get attribution;

  /// Có token Mapbox công khai (pk.*) → Mapbox; chưa có → OpenStreetMap (chỉ dev, theo chính sách OSM).
  static MapTiles current() =>
      AppConfig.mapboxPublicToken.startsWith('pk.') ? MapboxTiles(AppConfig.mapboxPublicToken) : const OsmTiles();
}

class OsmTiles implements MapTiles {
  const OsmTiles();
  @override
  String get urlTemplate => 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  @override
  String get attribution => '© OpenStreetMap contributors';
}

class MapboxTiles implements MapTiles {
  const MapboxTiles(this.token);
  final String token;
  @override
  String get urlTemplate =>
      'https://api.mapbox.com/styles/v1/mapbox/streets-v12/tiles/256/{z}/{x}/{y}@2x?access_token=$token';
  @override
  String get attribution => '© Mapbox © OpenStreetMap';
}
