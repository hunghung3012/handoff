import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../di/injector.dart';
import 'app_map.dart';
import 'geo_point.dart';
import 'geocoding_repository.dart';
import 'location_service.dart';
import 'map_config.dart';

/// Mở hộp thoại chọn địa điểm. Ghim đỏ gắn với toạ độ đã chọn: phóng to / thu nhỏ / kéo bản đồ không đổi điểm.
/// Đổi điểm bằng: chạm vào bản đồ, kéo thả ghim, tìm địa chỉ, hoặc "Vị trí hiện tại". Bấm OK.
/// Dùng cho mọi tính năng cần chọn vị trí (dự án, văn phòng thợ…). Trả null nếu huỷ.
Future<Place?> pickLocation(
  BuildContext context, {
  Place? initial,
  bool startWithGps = false,
  String title = 'Chọn vị trí',
}) =>
    showDialog<Place>(
      context: context,
      builder: (_) => LocationPickerDialog(initial: initial, startWithGps: startWithGps, title: title),
    );

class LocationPickerDialog extends StatefulWidget {
  const LocationPickerDialog({
    super.key,
    this.initial,
    this.startWithGps = false,
    this.title = 'Chọn vị trí',
    this.geocoding,
    this.location,
    this.config,
  });

  final Place? initial;
  final bool startWithGps;
  final String title;

  /// Mặc định lấy từ DI; test truyền bản giả.
  final GeocodingRepository? geocoding;
  final LocationService? location;
  final MapConfig? config;

  @override
  State<LocationPickerDialog> createState() => _LocationPickerDialogState();
}

class _LocationPickerDialogState extends State<LocationPickerDialog> {
  final _map = MapController();
  final _q = TextEditingController();
  late final GeocodingRepository _geo = widget.geocoding ?? getIt<GeocodingRepository>();
  late final LocationService _loc = widget.location ?? getIt<LocationService>();
  late final MapConfig _cfg = widget.config ?? getIt<MapConfig>();

  /// Điểm đã chọn (đầu nhọn ghim). Chỉ đổi khi người dùng chạm / kéo ghim / chọn kết quả tìm / GPS.
  late GeoPoint _pin = widget.initial?.point ?? _cfg.defaultCenter;

  /// Địa chỉ của _pin; null khi đang dò hoặc vừa đổi điểm.
  late Place? _place = widget.initial;
  late PlaceSource _source = widget.initial?.source ?? PlaceSource.map;
  String? _status;
  List<Place> _results = [];

  @override
  void initState() {
    super.initState();
    if (widget.startWithGps) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _gps());
    } else if (_place == null) {
      _lookup();
    }
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  /// Đặt ghim ở điểm mới rồi dò địa chỉ. [follow] → căn bản đồ về ghim.
  void _setPin(GeoPoint p, PlaceSource source, {bool follow = false, double? zoom}) {
    setState(() {
      _pin = p;
      _source = source;
      _place = null;
      _results = [];
    });
    if (follow) _map.move(p.latLng, zoom ?? _map.camera.zoom);
    _lookup();
  }

  Future<void> _lookup() async {
    final at = _pin;
    setState(() => _status = 'Đang tìm địa chỉ…');
    final r = await _geo.reverse(at);
    if (!mounted || at != _pin) return;
    setState(() => r.when(
          ok: (p) {
            _place = p?.copyWith(point: at, source: _source);
            _status = p == null ? 'Không tìm thấy địa chỉ ở điểm này' : null;
          },
          err: (e) => _status = e.message,
        ));
  }

  Future<void> _gps() async {
    setState(() => _status = 'Đang lấy vị trí hiện tại…');
    try {
      final p = await _loc.current();
      if (mounted) _setPin(p, PlaceSource.gps, follow: true, zoom: 17);
    } on LocationFailure catch (e) {
      if (mounted) setState(() => _status = e.message);
    }
  }

  Future<void> _search() async {
    final q = _q.text.trim();
    if (q.length < 2) return;
    // Ưu tiên kết quả gần vùng đang xem.
    final r = await _geo.search(q, near: GeoPoint.of(_map.camera.center));
    if (!mounted) return;
    setState(() => r.when(
          ok: (v) => (_results = v, _status = v.isEmpty ? 'Không tìm thấy "$q"' : null),
          err: (e) => _status = e.message,
        ));
  }

  void _choose(Place p) {
    setState(() {
      _pin = p.point;
      _source = PlaceSource.search;
      _place = p.copyWith(source: PlaceSource.search);
      _results = [];
      _status = null;
    });
    _map.move(p.point.latLng, 17);
  }

  /// OK luôn trả được địa điểm: chưa dò ra địa chỉ thì dùng toạ độ làm chữ.
  Place get _result => _place ?? Place(point: _pin, addressText: _pin.format(), source: _source);

  @override
  Widget build(BuildContext context) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720, maxHeight: 640),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    key: const Key('location-search'),
                    controller: _q,
                    onSubmitted: (_) => _search(),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Tìm địa chỉ…',
                      suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: _search),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(onPressed: _gps, icon: const Icon(Icons.my_location), label: const Text('Vị trí hiện tại')),
              ]),
            ),
            for (final x in _results)
              ListTile(dense: true, leading: const Icon(Icons.place_outlined), title: Text(x.addressText), onTap: () => _choose(x)),
            Expanded(
              child: Stack(children: [
                AppMap(
                  center: _pin,
                  controller: _map,
                  config: _cfg,
                  zoomButtons: true,
                  onTap: (p) => _setPin(p, PlaceSource.map),
                  markers: [
                    MapMarker(
                      _pin,
                      key: const Key('location-pin'),
                      draggable: true,
                      onDrag: (p) => setState(() => (_pin = p, _place = null, _status = null)),
                      onDragEnd: (p) => _setPin(p, PlaceSource.map),
                    ),
                  ],
                ),
                // Lỡ kéo bản đồ đi xa: căn lại về ghim (giữ mức phóng).
                Positioned(
                  left: 8,
                  top: 8,
                  child: FilledButton.tonalIcon(
                    key: const Key('location-recenter'),
                    onPressed: () => _map.move(_pin.latLng, _map.camera.zoom),
                    icon: const Icon(Icons.center_focus_strong, size: 18),
                    label: const Text('Về ghim'),
                  ),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Chạm vào bản đồ hoặc kéo ghim để đổi vị trí. Phóng to / thu nhỏ không làm đổi ghim.',
                    style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 4),
                Text(_place?.addressText ?? '—', key: const Key('location-address'), maxLines: 2, overflow: TextOverflow.ellipsis),
                Text(_pin.format(), key: const Key('location-coords'), style: Theme.of(context).textTheme.bodySmall),
                // Trạng thái / lỗi (đang dò, không tìm thấy, bị từ chối quyền…) luôn hiện, kể cả khi đã có địa chỉ.
                if (_status != null)
                  Text(_status!, style: Theme.of(context).textTheme.bodySmall?.copyWith(fontStyle: FontStyle.italic)),
                const SizedBox(height: 8),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
                  const SizedBox(width: 8),
                  FilledButton(onPressed: () => Navigator.pop(context, _result), child: const Text('OK')),
                ]),
              ]),
            ),
          ]),
        ),
      );
}
