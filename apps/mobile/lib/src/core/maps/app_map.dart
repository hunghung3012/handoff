import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../di/injector.dart';
import 'geo_point.dart';
import 'map_config.dart';

/// Một ghim trên bản đồ, gắn với toạ độ (không phải icon vẽ giữa màn hình): phóng to / thu nhỏ / kéo bản đồ
/// thì ghim vẫn nằm đúng điểm. `draggable` → kéo thả ghim để đổi điểm.
class MapMarker {
  const MapMarker(
    this.point, {
    this.color = Colors.red,
    this.size = 44,
    this.tooltip,
    this.draggable = false,
    this.onDrag,
    this.onDragEnd,
    this.key,
  });
  final GeoPoint point;
  final Color color;
  final double size;
  final String? tooltip;
  final bool draggable;

  /// Đang kéo (cập nhật liên tục, chưa nên dò địa chỉ).
  final void Function(GeoPoint point)? onDrag;

  /// Thả ghim ở điểm mới.
  final void Function(GeoPoint point)? onDragEnd;
  final Key? key;
}

/// Đầu nhọn của icon `Icons.location_on` nằm ở 22/24 chiều cao (lưới 24 px của Material Icons).
/// Marker đặt sao cho điểm toạ độ trùng đầu nhọn: alignment.y = 1 − 2·(22/24) = −5/6.
const pinTipFraction = 22 / 24;
const pinAlignment = Alignment(0, 1 - 2 * pinTipFraction);

/// Bản đồ dùng chung cho mọi tính năng: ảnh nền theo MapConfig, ghim, chạm, điều khiển, ghi nguồn.
/// Tính năng mới chỉ cần AppMap(center:…, markers:…) — không gọi flutter_map / Mapbox trực tiếp.
class AppMap extends StatelessWidget {
  const AppMap({
    super.key,
    required this.center,
    this.zoom,
    this.markers = const [],
    this.interactive = true,
    this.zoomButtons = false,
    this.controller,
    this.onTap,
    this.onMoved,
    this.overlays = const [],
    this.config,
  });

  /// Tâm lúc mở bản đồ (sau đó người dùng kéo tự do; đổi tâm bằng controller.move).
  final GeoPoint center;
  final double? zoom;
  final List<MapMarker> markers;

  /// false → bản đồ chỉ xem (không kéo / phóng), hợp cho thẻ xem trước.
  final bool interactive;

  /// Hiện nút +/− (phóng quanh tâm màn hình, không đổi ghim).
  final bool zoomButtons;
  final MapController? controller;
  final void Function(GeoPoint point)? onTap;

  /// Khung nhìn đổi; `byUser` = do người dùng kéo / phóng (không phải controller.move).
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
        // Không xoay: ghim luôn thẳng, toạ độ kéo thả không phải tính góc.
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
                key: m.key,
                point: m.point.latLng,
                width: m.size,
                height: m.size,
                alignment: pinAlignment,
                child: m.draggable ? _DraggablePin(marker: m) : _Pin(marker: m),
              ),
          ]),
        if (zoomButtons && interactive) const _ZoomButtons(),
        cfg.tiles.attribution(),
      ],
    );
  }
}

class _Pin extends StatelessWidget {
  const _Pin({required this.marker});
  final MapMarker marker;
  @override
  Widget build(BuildContext context) {
    final icon = Icon(Icons.location_on, color: marker.color, size: marker.size);
    return marker.tooltip == null ? icon : Tooltip(message: marker.tooltip!, child: icon);
  }
}

/// Kéo ghim: tính toạ độ từ vị trí màn hình của đầu nhọn + quãng đã kéo (bản đồ không xoay).
class _DraggablePin extends StatefulWidget {
  const _DraggablePin({required this.marker});
  final MapMarker marker;
  @override
  State<_DraggablePin> createState() => _DraggablePinState();
}

class _DraggablePinState extends State<_DraggablePin> {
  Offset? _start;
  Offset _moved = Offset.zero;
  GeoPoint? _last;

  GeoPoint _at(MapCamera cam) => GeoPoint.of(cam.screenOffsetToLatLng(_start! + _moved));

  void _finish() {
    final p = _last;
    setState(() => (_start = null, _last = null));
    if (p != null) widget.marker.onDragEnd?.call(p);
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: _start == null ? SystemMouseCursors.grab : SystemMouseCursors.grabbing,
        // Nhận cử chỉ ngay khi chạm vào ghim (trước bộ nhận kéo của bản đồ), nên kéo ghim không kéo bản đồ.
        child: RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures: {
            _EagerPanRecognizer: GestureRecognizerFactoryWithHandlers<_EagerPanRecognizer>(
              () => _EagerPanRecognizer(debugOwner: this),
              (r) => r
                ..dragStartBehavior = DragStartBehavior.down
                ..onStart = (_) {
                  final cam = MapCamera.of(context);
                  setState(() {
                    _start = cam.latLngToScreenOffset(widget.marker.point.latLng);
                    _moved = Offset.zero;
                  });
                }
                ..onUpdate = (d) {
                  if (_start == null) return;
                  _moved += d.delta;
                  _last = _at(MapCamera.of(context));
                  widget.marker.onDrag?.call(_last!);
                }
                ..onEnd = (_) {
                  _finish();
                }
                ..onCancel = _finish,
            ),
          },
          child: _Pin(marker: widget.marker),
        ),
      );
}

/// Thắng ngay trong gesture arena khi con trỏ đặt xuống ghim (bản đồ dùng team kéo ngang/dọc + scale).
class _EagerPanRecognizer extends PanGestureRecognizer {
  _EagerPanRecognizer({super.debugOwner});
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

/// Nút +/− phóng quanh tâm màn hình (ghim là marker theo toạ độ nên không lệch).
class _ZoomButtons extends StatelessWidget {
  const _ZoomButtons();
  @override
  Widget build(BuildContext context) {
    final ctl = MapController.of(context);
    final cam = MapCamera.of(context);
    void zoomBy(double d) => ctl.move(cam.center, (cam.zoom + d).clamp(cam.minZoom ?? 2, cam.maxZoom ?? 19));
    return Align(
      alignment: Alignment.topRight,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Material(
          elevation: 2,
          borderRadius: BorderRadius.circular(8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            IconButton(key: const Key('map-zoom-in'), tooltip: 'Phóng to', icon: const Icon(Icons.add), onPressed: () => zoomBy(1)),
            IconButton(key: const Key('map-zoom-out'), tooltip: 'Thu nhỏ', icon: const Icon(Icons.remove), onPressed: () => zoomBy(-1)),
          ]),
        ),
      ),
    );
  }
}
