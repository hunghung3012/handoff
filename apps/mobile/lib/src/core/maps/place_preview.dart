import 'package:flutter/material.dart';

import '../di/injector.dart';

import 'app_map.dart';
import 'directions.dart';
import 'geo_point.dart';
import 'map_config.dart';

/// Thẻ xem nhanh 1 địa điểm: bản đồ nhỏ chỉ xem + ghim + địa chỉ + nút chỉ đường Google Maps.
/// [MapConfig.previewMaps] = false → bỏ bản đồ, chỉ còn địa chỉ + nút chỉ đường.
class PlacePreview extends StatelessWidget {
  const PlacePreview({super.key, required this.place, this.height = 140, this.config});
  final Place place;
  final double height;
  final MapConfig? config;

  @override
  Widget build(BuildContext context) {
    final cfg = config ?? getIt<MapConfig>();
    return Card(
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (cfg.previewMaps)
            SizedBox(
              height: height,
              child: AppMap(center: place.point, markers: [MapMarker(place.point)], interactive: false, config: cfg),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
            child: Row(children: [
              const Icon(Icons.place_outlined, size: 18),
              const SizedBox(width: 6),
              Expanded(child: Text(place.addressText, maxLines: 2, overflow: TextOverflow.ellipsis)),
              TextButton.icon(
                onPressed: () => openDirections(place.point),
                icon: const Icon(Icons.directions, size: 18),
                label: const Text('Chỉ đường'),
              ),
            ]),
          ),
        ]),
      );
  }
}
