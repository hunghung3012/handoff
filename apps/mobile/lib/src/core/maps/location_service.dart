import 'package:geolocator/geolocator.dart';

import 'geo_point.dart';

/// Lỗi lấy vị trí, thông điệp tiếng Việt hiển thị thẳng cho người dùng.
class LocationFailure implements Exception {
  const LocationFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Vị trí hiện tại của thiết bị (xin quyền khi cần). Tách interface để test / thay thư viện.
abstract class LocationService {
  /// Ném [LocationFailure] khi tắt định vị, bị từ chối quyền hoặc quá thời gian.
  Future<GeoPoint> current();
}

class GeolocatorLocationService implements LocationService {
  const GeolocatorLocationService({this.timeLimit = const Duration(seconds: 15)});
  final Duration timeLimit;

  @override
  Future<GeoPoint> current() async {
    if (!await Geolocator.isLocationServiceEnabled()) throw const LocationFailure('Thiết bị đang tắt định vị');
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      throw const LocationFailure('Chưa được cho phép lấy vị trí. Kéo bản đồ để chọn tay.');
    }
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(accuracy: LocationAccuracy.high, timeLimit: timeLimit),
      );
      return GeoPoint(p.latitude, p.longitude);
    } on Exception catch (e) {
      throw LocationFailure('Không lấy được vị trí: $e');
    }
  }
}
