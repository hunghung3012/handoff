import 'package:equatable/equatable.dart';
import 'package:latlong2/latlong.dart';

/// Một toạ độ. Tách khỏi kiểu của thư viện bản đồ để model / repository không phụ thuộc flutter_map.
class GeoPoint extends Equatable {
  const GeoPoint(this.lat, this.lng);
  final double lat;
  final double lng;

  LatLng get latLng => LatLng(lat, lng);
  factory GeoPoint.of(LatLng p) => GeoPoint(p.latitude, p.longitude);

  String format([int digits = 6]) => '${lat.toStringAsFixed(digits)}, ${lng.toStringAsFixed(digits)}';

  @override
  List<Object?> get props => [lat, lng];
}

/// Người dùng chọn địa điểm bằng cách nào (khớp `place.source` ở gateway).
enum PlaceSource { map, gps, search, manual }

/// Địa điểm chuẩn hoá dùng chung (khớp kiểu `place` ở gateway/Postgres, ADR-0008).
class Place extends Equatable {
  const Place({required this.point, required this.addressText, this.placeId, this.provider, this.source = PlaceSource.map});

  final GeoPoint point;
  final String addressText;
  final String? placeId;

  /// mapbox | nominatim | fake
  final String? provider;
  final PlaceSource source;

  Place copyWith({GeoPoint? point, String? addressText, PlaceSource? source}) => Place(
        point: point ?? this.point,
        addressText: addressText ?? this.addressText,
        placeId: placeId,
        provider: provider,
        source: source ?? this.source,
      );

  /// Đọc `place` (có source) hoặc kết quả dò của /v1/geo (chưa có source → [fallback]).
  factory Place.fromJson(Map<String, dynamic> j, {PlaceSource fallback = PlaceSource.search}) => Place(
        point: GeoPoint((j['lat'] as num).toDouble(), (j['lng'] as num).toDouble()),
        addressText: j['addressText'] as String,
        placeId: j['placeId'] as String?,
        provider: j['provider'] as String?,
        source: PlaceSource.values.asNameMap()[j['source']] ?? fallback,
      );

  static Place? tryParse(Object? j) => j is Map<String, dynamic> ? Place.fromJson(j) : null;

  Map<String, dynamic> toJson() => {
        'lat': point.lat,
        'lng': point.lng,
        'addressText': addressText,
        'placeId': ?placeId,
        'provider': ?provider,
        'source': source.name,
      };

  @override
  List<Object?> get props => [point, addressText, placeId, provider, source];
}
