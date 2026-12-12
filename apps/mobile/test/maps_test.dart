import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/core/maps/maps.dart';
import 'package:handoff_mobile/src/core/network/api_exception.dart';
import 'package:handoff_mobile/src/core/result/result.dart';

/// Ảnh nền rỗng: test không gọi mạng.
class _NoTiles extends MapTiles {
  const _NoTiles();
  @override
  Widget tileLayer() => const SizedBox.shrink();
  @override
  Widget attribution() => const SizedBox.shrink();
}

class _FakeGeocoding implements GeocodingRepository {
  final reverseCalls = <GeoPoint>[];
  @override
  Future<Result<Place?>> reverse(GeoPoint p) async {
    reverseCalls.add(p);
    return Ok(Place(point: p, addressText: 'Gần ${p.format(3)}', provider: 'fake'));
  }

  @override
  Future<Result<List<Place>>> search(String q, {GeoPoint? near, int limit = 5}) async => q == 'lỗi'
      ? const Err(ApiException('RATE_LIMITED', 'Gọi bản đồ quá nhiều'))
      : Ok([Place(point: const GeoPoint(21.0081, 105.8462), addressText: '$q, Hai Bà Trưng', placeId: 'address.9', provider: 'fake')]);
}

class _FakeLocation implements LocationService {
  _FakeLocation([this.failure]);
  final LocationFailure? failure;
  @override
  Future<GeoPoint> current() async => failure == null ? const GeoPoint(10.7769, 106.7009) : throw failure!;
}

const _cfg = MapConfig(tiles: _NoTiles());

/// Mở picker trong 1 app tối thiểu; trả về hàm đọc kết quả sau khi đóng.
Future<Place? Function()> _open(WidgetTester t, {LocationService? location, Place? initial, _FakeGeocoding? geo}) async {
  Place? result;
  await t.pumpWidget(MaterialApp(
    home: Builder(
      builder: (ctx) => TextButton(
        onPressed: () async => result = await showDialog<Place>(
          context: ctx,
          builder: (_) => LocationPickerDialog(
            initial: initial,
            geocoding: geo ?? _FakeGeocoding(),
            location: location ?? _FakeLocation(),
            config: _cfg,
            debounce: Duration.zero,
          ),
        ),
        child: const Text('mở'),
      ),
    ),
  ));
  await t.tap(find.text('mở'));
  await t.pumpAndSettle();
  return () => result;
}

void main() {
  group('Place', () {
    test('toJson / fromJson khớp kiểu place của gateway, thiếu source → fallback', () {
      const p = Place(point: GeoPoint(21.03, 105.8), addressText: 'Cầu Giấy', placeId: 'x', provider: 'mapbox', source: PlaceSource.gps);
      expect(p.toJson(), {'lat': 21.03, 'lng': 105.8, 'addressText': 'Cầu Giấy', 'placeId': 'x', 'provider': 'mapbox', 'source': 'gps'});
      expect(Place.fromJson(p.toJson()), p);
      expect(Place.fromJson({'lat': 1, 'lng': 2, 'addressText': 'a'}).source, PlaceSource.search);
      expect(const Place(point: GeoPoint(1, 2), addressText: 'a').toJson().containsKey('placeId'), isFalse);
      expect(Place.tryParse(null), isNull);
    });

    test('link chỉ đường Google Maps', () {
      expect(googleMapsDirectionsUri(const GeoPoint(21.0285, 105.8542)).toString(),
          'https://www.google.com/maps/dir/?api=1&destination=21.0285%2C105.8542');
    });
  });

  group('LocationPickerDialog', () {
    testWidgets('mở ra dò địa chỉ tâm bản đồ; OK trả địa điểm source=map', (t) async {
      final geo = _FakeGeocoding();
      final result = await _open(t, geo: geo);
      expect(geo.reverseCalls.single, MapConfig.hanoi);
      expect(find.text('Gần 21.029, 105.854'), findsOneWidget);
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(result(), isA<Place>().having((p) => p.source, 'source', PlaceSource.map).having((p) => p.point, 'point', MapConfig.hanoi));
    });

    testWidgets('tìm địa chỉ → chọn kết quả → OK trả source=search có placeId', (t) async {
      final result = await _open(t);
      await t.enterText(find.byKey(const Key('location-search')), 'Đại Cồ Việt');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      await t.tap(find.text('Đại Cồ Việt, Hai Bà Trưng'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('location-address')), findsOneWidget);
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(result()!.toJson(), containsPair('placeId', 'address.9'));
      expect(result()!.source, PlaceSource.search);
      expect(result()!.point, const GeoPoint(21.0081, 105.8462));
    });

    testWidgets('lỗi tìm kiếm hiện thông điệp của gateway', (t) async {
      await _open(t);
      await t.enterText(find.byKey(const Key('location-search')), 'lỗi');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(find.text('Gọi bản đồ quá nhiều'), findsOneWidget);
    });

    testWidgets('vị trí hiện tại: thành công → source=gps; bị từ chối quyền → hiện lý do', (t) async {
      final result = await _open(t);
      await t.tap(find.text('Vị trí hiện tại'));
      await t.pumpAndSettle();
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(result()!.source, PlaceSource.gps);
      expect(result()!.point, const GeoPoint(10.7769, 106.7009));

      await _open(t, location: _FakeLocation(const LocationFailure('Chưa được cho phép lấy vị trí')));
      await t.tap(find.text('Vị trí hiện tại'));
      await t.pumpAndSettle();
      expect(find.text('Chưa được cho phép lấy vị trí'), findsOneWidget);
    });

    testWidgets('có sẵn địa điểm ban đầu thì không dò lại, Huỷ trả null', (t) async {
      final geo = _FakeGeocoding();
      final result = await _open(t, geo: geo, initial: const Place(point: GeoPoint(21, 105), addressText: 'Văn phòng cũ'));
      expect(geo.reverseCalls, isEmpty);
      expect(find.text('Văn phòng cũ'), findsOneWidget);
      await t.tap(find.text('Huỷ'));
      await t.pumpAndSettle();
      expect(result(), isNull);
    });
  });

  testWidgets('PlacePreview: bản đồ nhỏ + địa chỉ + nút chỉ đường', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(body: PlacePreview(place: Place(point: GeoPoint(21, 105), addressText: 'Công trình A'), config: _cfg)),
    ));
    expect(find.text('Công trình A'), findsOneWidget);
    expect(find.text('Chỉ đường'), findsOneWidget);
    expect(find.byType(AppMap), findsOneWidget);
  });
}
