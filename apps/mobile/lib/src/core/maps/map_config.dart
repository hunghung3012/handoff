import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_config.dart';
import 'geo_point.dart';

/// Nguồn ảnh nền bản đồ. Đổi nhà cung cấp = thêm 1 lớp, không sửa màn hình (ADR-0008).
abstract class MapTiles {
  const MapTiles();

  /// Lớp ảnh nền đặt dưới cùng của FlutterMap.
  Widget tileLayer();

  /// Ghi nguồn bắt buộc theo điều khoản nhà cung cấp.
  Widget attribution();
}

class OsmTiles extends MapTiles {
  const OsmTiles();
  @override
  Widget tileLayer() => TileLayer(
        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        userAgentPackageName: MapConfig.userAgentPackageName,
      );
  @override
  Widget attribution() => const _Attribution([('© OpenStreetMap contributors', 'https://www.openstreetmap.org/copyright')]);
}

/// Mapbox Static Tiles API (raster). Điều khoản: hiện chữ "mapbox" + "© Mapbox © OpenStreetMap Improve this map".
class MapboxTiles extends MapTiles {
  const MapboxTiles(this.token, {this.style = 'mapbox/streets-v12'});
  final String token;
  final String style;
  @override
  Widget tileLayer() => TileLayer(
        urlTemplate: 'https://api.mapbox.com/styles/v1/$style/tiles/256/{z}/{x}/{y}@2x?access_token=$token',
        userAgentPackageName: MapConfig.userAgentPackageName,
        tileDimension: 256,
      );
  @override
  Widget attribution() => Stack(children: [
        const Positioned(left: 6, bottom: 4, child: _MapboxWordmark()),
        const _Attribution([
          ('© Mapbox', 'https://www.mapbox.com/about/maps/'),
          ('© OpenStreetMap', 'https://www.openstreetmap.org/copyright'),
          ('Improve this map', 'https://www.mapbox.com/map-feedback/'),
        ]),
      ]);
}

class _MapboxWordmark extends StatelessWidget {
  const _MapboxWordmark();
  @override
  Widget build(BuildContext context) => const IgnorePointer(
        child: Text(
          'mapbox',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 13,
            color: Colors.black87,
            shadows: [Shadow(color: Colors.white, blurRadius: 3)],
          ),
        ),
      );
}

/// Ghi nguồn dạng chữ có link, mở sẵn (thu gọn khi người dùng kéo bản đồ, bấm (i) để mở lại).
class _Attribution extends StatelessWidget {
  const _Attribution(this.links);
  final List<(String, String)> links;
  @override
  Widget build(BuildContext context) => ExpandableAttributionLayer(
        initialExpansionDuration: null,
        forceInitialExpansionDurationElapse: false,
        expandedBuilder: (_) => Wrap(spacing: 6, children: [
          for (final (text, url) in links)
            GestureDetector(
              onTap: () => _open(url),
              child: Text(text, style: const TextStyle(fontSize: 11, decoration: TextDecoration.underline)),
            ),
        ]),
      );
}

Future<void> _open(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

/// Cấu hình bản đồ dùng chung, đọc từ --dart-define (AppConfig). Không hard-code token.
class MapConfig {
  const MapConfig({required this.tiles, this.defaultCenter = hanoi, this.defaultZoom = 16, this.previewMaps = true});

  static const userAgentPackageName = 'vn.handoff.handoff_mobile';
  static const hanoi = GeoPoint(21.0285, 105.8542);

  final MapTiles tiles;
  final GeoPoint defaultCenter;
  final double defaultZoom;

  /// Thẻ xem trước địa điểm ([PlacePreview]) có vẽ bản đồ nhỏ không. false → chỉ địa chỉ + nút chỉ đường.
  /// Màn chọn vị trí (nhập địa chỉ) luôn có bản đồ. Tắt mặc định: ảnh nền Mapbox từ mạng máy dev mất 2,5–9 s/ô,
  /// dải bản đồ xám nhiều giây làm màn chi tiết dự án trông như chưa tải xong. Bật: --dart-define MAP_PREVIEW=true.
  final bool previewMaps;

  /// Có token Mapbox công khai (pk.*) → Mapbox; chưa có → OpenStreetMap (chỉ dev, theo chính sách OSM).
  factory MapConfig.fromEnvironment() => MapConfig(
        tiles: AppConfig.mapboxPublicToken.startsWith('pk.')
            ? MapboxTiles(AppConfig.mapboxPublicToken, style: AppConfig.mapboxStyle)
            : const OsmTiles(),
        previewMaps: AppConfig.mapPreview,
      );
}
