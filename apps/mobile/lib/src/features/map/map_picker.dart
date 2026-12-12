import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../core/di/injector.dart';
import '../../core/network/api_client.dart';
import '../../core/result/result.dart';
import 'map_tiles.dart';

typedef Json = Map<String, dynamic>;

/// Dò địa chỉ qua gateway (Mapbox hoặc Nominatim ở server).
class GeoRepository {
  GeoRepository(this._api);
  final ApiClient _api;

  Future<Result<Json?>> reverse(LatLng p) =>
      _api.get('/v1/geo/reverse?lat=${p.latitude}&lng=${p.longitude}', (j) => (j as Json)['place'] as Json?);

  Future<Result<List<Json>>> search(String q, LatLng near) => _api.get(
        '/v1/geo/search?q=${Uri.encodeQueryComponent(q)}&lat=${near.latitude}&lng=${near.longitude}',
        (j) => [for (final x in (j as Json)['items'] as List) x as Json],
      );
}

class PickedPlace {
  const PickedPlace({required this.address, required this.lat, required this.lng, required this.source});
  final String address;
  final double lat;
  final double lng;

  /// map | gps | search
  final String source;
}

/// Mở hộp thoại chọn vị trí: ghim đỏ cố định giữa bản đồ, kéo bản đồ để chỉnh.
Future<PickedPlace?> pickPlace(BuildContext context, {LatLng? initial, bool startWithGps = false}) =>
    showDialog<PickedPlace>(
      context: context,
      builder: (_) => _MapPickerDialog(initial: initial, startWithGps: startWithGps),
    );

class _MapPickerDialog extends StatefulWidget {
  const _MapPickerDialog({this.initial, this.startWithGps = false});
  final LatLng? initial;
  final bool startWithGps;
  @override
  State<_MapPickerDialog> createState() => _MapPickerDialogState();
}

class _MapPickerDialogState extends State<_MapPickerDialog> {
  static const _hanoi = LatLng(21.0285, 105.8542);
  final _map = MapController();
  final _repo = getIt<GeoRepository>();
  final _q = TextEditingController();
  final _tiles = MapTiles.current();
  late LatLng _center = widget.initial ?? _hanoi;
  String? _address;
  String _source = 'map';
  String? _status;
  List<Json> _results = [];
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    if (widget.startWithGps) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _gps());
    } else {
      _lookup();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _moved(MapCamera cam, bool byUser) {
    _center = cam.center;
    if (byUser) _source = 'map';
    _debounce?.cancel();
    // Chờ người dùng dừng kéo 0,7 s mới dò địa chỉ (Nominatim ≤ 1 request/giây).
    _debounce = Timer(const Duration(milliseconds: 700), _lookup);
    setState(() {});
  }

  Future<void> _lookup() async {
    final at = _center;
    setState(() => _status = 'Đang tìm địa chỉ…');
    final r = await _repo.reverse(at);
    if (!mounted || at != _center) return;
    setState(() => r.when(
          ok: (p) => (_address = p?['address'] as String?, _status = p == null ? 'Không tìm thấy địa chỉ ở điểm này' : null),
          err: (e) => _status = e.message,
        ));
  }

  Future<void> _gps() async {
    setState(() => _status = 'Đang lấy vị trí hiện tại…');
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        setState(() => _status = 'Thiết bị đang tắt định vị');
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        setState(() => _status = 'Chưa được cho phép lấy vị trí. Kéo bản đồ để chọn tay.');
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 15)),
      );
      _center = LatLng(pos.latitude, pos.longitude);
      _source = 'gps';
      _map.move(_center, 17);
      await _lookup();
    } on Exception catch (e) {
      if (mounted) setState(() => _status = 'Không lấy được vị trí: $e');
    }
  }

  Future<void> _search() async {
    final q = _q.text.trim();
    if (q.length < 2) return;
    final r = await _repo.search(q, _center);
    if (!mounted) return;
    setState(() => r.when(ok: (v) => _results = v, err: (e) => _status = e.message));
  }

  void _choose(Json x) {
    _center = LatLng((x['lat'] as num).toDouble(), (x['lng'] as num).toDouble());
    _address = x['address'] as String;
    _source = 'search';
    _results = [];
    _map.move(_center, 17);
    setState(() {});
  }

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
              ListTile(dense: true, leading: const Icon(Icons.place_outlined), title: Text(x['address'] as String), onTap: () => _choose(x)),
            Expanded(
              child: Stack(alignment: Alignment.center, children: [
                FlutterMap(
                  mapController: _map,
                  options: MapOptions(
                    initialCenter: _center,
                    initialZoom: 16,
                    onPositionChanged: _moved,
                  ),
                  children: [
                    TileLayer(urlTemplate: _tiles.urlTemplate, userAgentPackageName: 'vn.handoff.app'),
                  ],
                ),
                // Ghi nguồn bản đồ (bắt buộc theo điều khoản OSM / Mapbox).
                Positioned(
                  right: 4,
                  bottom: 4,
                  child: ColoredBox(
                    color: Colors.white70,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      child: Text(_tiles.attribution, style: const TextStyle(fontSize: 10)),
                    ),
                  ),
                ),
                // Ghim đỏ cố định ở giữa: mũi ghim (đáy icon) trùng tâm bản đồ.
                const IgnorePointer(
                  child: Padding(
                    padding: EdgeInsets.only(bottom: 40),
                    child: Icon(Icons.location_on, color: Colors.red, size: 44),
                  ),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_address ?? _status ?? '', maxLines: 2, overflow: TextOverflow.ellipsis),
                Text('${_center.latitude.toStringAsFixed(6)}, ${_center.longitude.toStringAsFixed(6)}',
                    style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 8),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => Navigator.pop(
                      context,
                      PickedPlace(
                        address: _address ?? '${_center.latitude.toStringAsFixed(6)}, ${_center.longitude.toStringAsFixed(6)}',
                        lat: _center.latitude,
                        lng: _center.longitude,
                        source: _source,
                      ),
                    ),
                    child: const Text('OK'),
                  ),
                ]),
              ]),
            ),
          ]),
        ),
      );
}
