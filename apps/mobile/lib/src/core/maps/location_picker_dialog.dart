import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../di/injector.dart';
import 'app_map.dart';
import 'geo_point.dart';
import 'geocoding_repository.dart';
import 'location_service.dart';
import 'map_config.dart';

/// Mở hộp thoại chọn địa điểm: ghim đỏ cố định giữa bản đồ, kéo bản đồ / tìm địa chỉ / lấy GPS, bấm OK.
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
    this.debounce = const Duration(milliseconds: 700),
  });

  final Place? initial;
  final bool startWithGps;
  final String title;

  /// Mặc định lấy từ DI; test truyền bản giả.
  final GeocodingRepository? geocoding;
  final LocationService? location;
  final MapConfig? config;

  /// Chờ người dùng dừng kéo rồi mới dò địa chỉ (giảm số lần gọi).
  final Duration debounce;

  @override
  State<LocationPickerDialog> createState() => _LocationPickerDialogState();
}

class _LocationPickerDialogState extends State<LocationPickerDialog> {
  final _map = MapController();
  final _q = TextEditingController();
  late final GeocodingRepository _geo = widget.geocoding ?? getIt<GeocodingRepository>();
  late final LocationService _loc = widget.location ?? getIt<LocationService>();
  late final MapConfig _cfg = widget.config ?? getIt<MapConfig>();
  late GeoPoint _center = widget.initial?.point ?? _cfg.defaultCenter;

  /// Địa điểm đang chọn (địa chỉ khớp _center), null khi đang dò.
  late Place? _place = widget.initial;
  PlaceSource _source = PlaceSource.map;
  String? _status;
  List<Place> _results = [];
  Timer? _debounce;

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
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _moved(GeoPoint c, bool byUser) {
    if (!byUser) return;
    _center = c;
    _source = PlaceSource.map;
    _place = null;
    _debounce?.cancel();
    _debounce = Timer(widget.debounce, _lookup);
    setState(() {});
  }

  Future<void> _lookup() async {
    final at = _center;
    setState(() => _status = 'Đang tìm địa chỉ…');
    final r = await _geo.reverse(at);
    if (!mounted || at != _center) return;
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
      if (!mounted) return;
      _center = p;
      _source = PlaceSource.gps;
      _map.move(p.latLng, 17);
      await _lookup();
    } on LocationFailure catch (e) {
      if (mounted) setState(() => _status = e.message);
    }
  }

  Future<void> _search() async {
    final q = _q.text.trim();
    if (q.length < 2) return;
    final r = await _geo.search(q, near: _center);
    if (!mounted) return;
    setState(() => r.when(
          ok: (v) => (_results = v, _status = v.isEmpty ? 'Không tìm thấy "$q"' : null),
          err: (e) => _status = e.message,
        ));
  }

  void _choose(Place p) {
    _debounce?.cancel();
    _center = p.point;
    _source = PlaceSource.search;
    _place = p.copyWith(source: PlaceSource.search);
    _results = [];
    _status = null;
    _map.move(p.point.latLng, 17);
    setState(() {});
  }

  /// OK luôn trả được địa điểm: chưa dò ra địa chỉ thì dùng toạ độ làm chữ.
  Place get _result => _place ?? Place(point: _center, addressText: _center.format(), source: _source);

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
              child: Stack(alignment: Alignment.center, children: [
                AppMap(center: _center, controller: _map, onMoved: _moved, config: _cfg),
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
                Text(_place?.addressText ?? '—', key: const Key('location-address'), maxLines: 2, overflow: TextOverflow.ellipsis),
                Text(_center.format(), style: Theme.of(context).textTheme.bodySmall),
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
