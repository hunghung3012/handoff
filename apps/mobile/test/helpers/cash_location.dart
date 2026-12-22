import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/core/di/injector.dart';
import 'package:handoff_mobile/src/core/maps/maps.dart';

/// G4 [3]: dùng bản đồ thật với lớp nền rỗng để test ghim mà không gọi mạng.
class _NoTiles extends MapTiles {
  const _NoTiles();
  @override
  Widget tileLayer() => const SizedBox.shrink();
  @override
  Widget attribution() => const SizedBox.shrink();
}

/// G4 [3]: tắt bản đồ nhúng như cấu hình mặc định của app.
void useOfflineMap() {
  getIt
    ..unregister<MapConfig>()
    ..registerSingleton(const MapConfig(tiles: _NoTiles(), previewMaps: false));
}

/// G4 [3]: cả lịch sử và tin chat đều mở đúng ghim chỉ xem, đóng xong vẫn thấy địa chỉ.
Future<void> checkCashLocation(WidgetTester t, Place place) async {
  final link = find.text('📍 ${place.addressText}');
  expect(link, findsOneWidget);
  expect(find.byType(AppMap), findsNothing);
  await t.ensureVisible(link);
  await t.pumpAndSettle();
  await t.tap(link);
  await t.pumpAndSettle();
  final map = t.widget<AppMap>(find.byType(AppMap));
  expect(map.center, place.point);
  expect(map.markers.single.point, place.point);
  expect(map.markers.single.draggable, isFalse);
  expect(map.interactive, isFalse);
  expect(find.text(place.addressText), findsOneWidget);
  await t.tap(find.text('Đóng'));
  await t.pumpAndSettle();
  expect(find.byType(AppMap), findsNothing);
  expect(link, findsOneWidget);
}
