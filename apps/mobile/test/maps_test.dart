import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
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
      : Ok([
          Place(
            point: const GeoPoint(21.0081, 105.8462),
            addressText: '$q, Hai Bà Trưng',
            placeId: 'address.9',
            provider: 'fake',
          ),
        ]);
}

class _FakeLocation implements LocationService {
  _FakeLocation([this.failure]);
  final LocationFailure? failure;
  @override
  Future<GeoPoint> current() async => failure == null ? const GeoPoint(10.7769, 106.7009) : throw failure!;
}

const _cfg = MapConfig(tiles: _NoTiles());

/// Mở picker trong 1 app tối thiểu; trả về hàm đọc kết quả sau khi đóng.
Future<Place? Function()> _open(
  WidgetTester t, {
  LocationService? location,
  Place? initial,
  _FakeGeocoding? geo,
}) async {
  Place? result;
  await t.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (ctx) => TextButton(
          onPressed: () async => result = await showDialog<Place>(
            context: ctx,
            builder: (_) => LocationPickerDialog(
              initial: initial,
              geocoding: geo ?? _FakeGeocoding(),
              location: location ?? _FakeLocation(),
              config: _cfg,
            ),
          ),
          child: const Text('mở'),
        ),
      ),
    ),
  );
  await t.tap(find.text('mở'));
  await t.pumpAndSettle();
  return () => result;
}

void main() {
  group('Place', () {
    test('toJson / fromJson khớp kiểu place của gateway, thiếu source → fallback', () {
      const p = Place(
        point: GeoPoint(21.03, 105.8),
        addressText: 'Cầu Giấy',
        placeId: 'x',
        provider: 'mapbox',
        source: PlaceSource.gps,
      );
      expect(p.toJson(), {
        'lat': 21.03,
        'lng': 105.8,
        'addressText': 'Cầu Giấy',
        'placeId': 'x',
        'provider': 'mapbox',
        'source': 'gps',
      });
      expect(Place.fromJson(p.toJson()), p);
      expect(Place.fromJson({'lat': 1, 'lng': 2, 'addressText': 'a'}).source, PlaceSource.search);
      expect(const Place(point: GeoPoint(1, 2), addressText: 'a').toJson().containsKey('placeId'), isFalse);
      expect(Place.tryParse(null), isNull);
    });

    test('link chỉ đường Google Maps', () {
      expect(
        googleMapsDirectionsUri(const GeoPoint(21.0285, 105.8542)).toString(),
        'https://www.google.com/maps/dir/?api=1&destination=21.0285%2C105.8542',
      );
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
      expect(
        result(),
        isA<Place>()
            .having((p) => p.source, 'source', PlaceSource.map)
            .having((p) => p.point, 'point', MapConfig.hanoi),
      );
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
      final result = await _open(
        t,
        geo: geo,
        initial: const Place(point: GeoPoint(21, 105), addressText: 'Văn phòng cũ'),
      );
      expect(geo.reverseCalls, isEmpty);
      expect(find.text('Văn phòng cũ'), findsOneWidget);
      await t.tap(find.text('Huỷ'));
      await t.pumpAndSettle();
      expect(result(), isNull);
    });
  });

  group('ghim cố định theo toạ độ (hồi quy: phóng to thì ghim chạy)', () {
    /// Toạ độ đang hiện ở ô "location-coords" của picker.
    String coords(WidgetTester t) => t.widget<Text>(find.byKey(const Key('location-coords'))).data!;

    testWidgets('nút +/−, con lăn chuột ở góc bản đồ, Về ghim: KHÔNG đổi điểm đã chọn', (t) async {
      final geo = _FakeGeocoding();
      final result = await _open(t, geo: geo);
      final before = coords(t);
      for (final k in ['map-zoom-in', 'map-zoom-in', 'map-zoom-out']) {
        await t.tap(find.byKey(Key(k)));
        await t.pumpAndSettle();
      }
      // Con lăn ở góc trên trái bản đồ: flutter_map phóng quanh con trỏ → tâm bản đồ đổi, ghim thì không.
      final corner = t.getTopLeft(find.byType(FlutterMap)) + const Offset(30, 60);
      t.binding.handlePointerEvent(PointerScrollEvent(position: corner, scrollDelta: const Offset(0, -300)));
      await t.pumpAndSettle();
      t.binding.handlePointerEvent(PointerScrollEvent(position: corner, scrollDelta: const Offset(0, 300)));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('location-recenter')));
      await t.pumpAndSettle();
      expect(coords(t), before);
      expect(geo.reverseCalls, hasLength(1), reason: 'không dò lại địa chỉ khi chỉ phóng / kéo bản đồ');
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(result()!.point, MapConfig.hanoi);
    });

    testWidgets('chạm vào bản đồ → đặt ghim ở điểm chạm; kéo ghim → đổi điểm, dò địa chỉ 1 lần khi thả', (t) async {
      final geo = _FakeGeocoding();
      final result = await _open(t, geo: geo);
      final map = t.getRect(find.byType(FlutterMap));
      await t.tapAt(map.center + const Offset(80, 0));
      await t.pump(const Duration(milliseconds: 400)); // chờ hết thời gian nhận double-tap
      await t.pumpAndSettle();
      expect(geo.reverseCalls, hasLength(2));
      final tapped = geo.reverseCalls.last;
      expect(tapped.lng, greaterThan(MapConfig.hanoi.lng));
      expect(tapped.lat, closeTo(MapConfig.hanoi.lat, 1e-4));

      await t.drag(find.byKey(const Key('location-pin')), const Offset(0, 60));
      await t.pumpAndSettle();
      expect(geo.reverseCalls, hasLength(3));
      expect(geo.reverseCalls.last.lat, lessThan(tapped.lat), reason: 'kéo xuống → vĩ độ giảm');
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(result()!.point, geo.reverseCalls.last);
      expect(result()!.source, PlaceSource.map);
    });

    testWidgets('đầu nhọn ghim neo đúng toạ độ ở mọi mức phóng; mở lại thì bản đồ căn giữa ghim', (t) async {
      const p = GeoPoint(21.03, 105.85);
      final ctl = MapController();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 300,
              child: AppMap(center: p, controller: ctl, markers: const [MapMarker(p)], config: _cfg),
            ),
          ),
        ),
      );
      void expectTipOnPoint() {
        final icon = t.getRect(find.byIcon(Icons.location_on));
        final tip = Offset(icon.center.dx, icon.top + icon.height * pinTipFraction);
        final want = t.getTopLeft(find.byType(FlutterMap)) + ctl.camera.latLngToScreenOffset(p.latLng);
        expect((tip - want).distance, lessThan(0.5), reason: 'zoom ${ctl.camera.zoom}');
      }

      expect((ctl.camera.center.latitude, ctl.camera.center.longitude), (p.lat, p.lng));
      expectTipOnPoint();
      for (final (dx, z) in [(0.0002, 18.0), (-0.01, 12.0), (0.0, 5.0)]) {
        ctl.move(GeoPoint(p.lat, p.lng + dx).latLng, z);
        await t.pump();
        expectTipOnPoint();
      }
    });
  });

  testWidgets('PlacePreview: bản đồ nhỏ + địa chỉ + nút chỉ đường', (t) async {
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PlacePreview(
            place: Place(point: GeoPoint(21, 105), addressText: 'Công trình A'),
            config: _cfg,
          ),
        ),
      ),
    );
    expect(find.text('Công trình A'), findsOneWidget);
    expect(find.text('Chỉ đường'), findsOneWidget);
    expect(find.byType(AppMap), findsOneWidget);
  });

  testWidgets('PlacePreview tắt bản đồ (previewMaps=false): chỉ địa chỉ + chỉ đường, không gọi ảnh nền', (t) async {
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PlacePreview(
            place: Place(point: GeoPoint(21, 105), addressText: 'Công trình A'),
            config: MapConfig(tiles: _NoTiles(), previewMaps: false),
          ),
        ),
      ),
    );
    expect(find.text('Công trình A'), findsOneWidget);
    expect(find.text('Chỉ đường'), findsOneWidget);
    expect(find.byType(AppMap), findsNothing);
  });
}
