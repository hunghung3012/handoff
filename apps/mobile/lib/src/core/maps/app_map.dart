import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../di/injector.dart';
import 'geo_point.dart';
import 'map_config.dart';

/// Một ghim trên bản đồ.
class MapMarker {
  const MapMarker(this.point, {this.color = Colors.red, this.size = 40, this.tooltip});
  final GeoPoint point;
  final Color color;
  final double size;
  final String? tooltip;
}

/// Bản đồ dùng chung cho mọi tính năng: ảnh nền theo MapConfig, ghim, chạm, điều khiển, ghi nguồn.
/// Tính năng mới chỉ cần AppMap(center:…, markers:…) — không gọi flutter_map / Mapbox trực tiếp.
class AppMap extends StatelessWidget {
  const AppMap({
    super.key,
    required this.center,
    this.zoom,
    this.markers = const [],
    this.interactive = true,
    this.controller,
    this.onTap,
    this.onMoved,
    this.overlays = const [],
    this.config,
  });

  final GeoPoint center;
  final double? zoom;
  final List<MapMarker> markers;

  /// false → bản đồ chỉ xem (không kéo / phóng), hợp cho thẻ xem trước.
  final bool interactive;
  final MapController? controller;
  final void Function(GeoPoint point)? onTap;

  /// Tâm bản đồ đổi; `byUser` = do người dùng kéo (không phải controller.move).
  final void Function(GeoPoint center, bool byUser)? onMoved;

  /// Lớp thêm phía trên ảnh nền và ghim (vd. polyline tuyến đường sau này).
  final List<Widget> overlays;

  /// Mặc định lấy từ DI (MapConfig.fromEnvironment). Test truyền bản giả.
  final MapConfig? config;

  @override
  Widget build(BuildContext context) {
    final cfg = config ?? getIt<MapConfig>();
    return FlutterMap(
      mapController: controller,
      options: MapOptions(
        initialCenter: center.latLng,
        initialZoom: zoom ?? cfg.defaultZoom,
        interactionOptions: InteractionOptions(flags: interactive ? InteractiveFlag.all & ~InteractiveFlag.rotate : InteractiveFlag.none),
        onTap: onTap == null ? null : (_, p) => onTap!(GeoPoint.of(p)),
        onPositionChanged: onMoved == null ? null : (cam, byUser) => onMoved!(GeoPoint.of(cam.center), byUser),
      ),
      children: [
        cfg.tiles.tileLayer(),
        ...overlays,
        if (markers.isNotEmpty)
          MarkerLayer(markers: [
            for (final m in markers)
              Marker(
                point: m.point.latLng,
                width: m.size,
                height: m.size,
                alignment: Alignment.topCenter,
                child: Tooltip(message: m.tooltip ?? '', child: Icon(Icons.location_on, color: m.color, size: m.size)),
              ),
          ]),
        cfg.tiles.attribution(),
      ],
    );
  }
}
