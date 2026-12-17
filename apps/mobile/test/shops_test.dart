import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/core/maps/maps.dart';
import 'package:handoff_mobile/src/features/shops/data/shops_repository.dart';
import 'package:handoff_mobile/src/features/shops/domain/shop.dart';
import 'package:handoff_mobile/src/features/shops/presentation/shops_screen.dart';

import 'helpers/fake_api.dart';
import 'helpers/ui.dart';

class _NoGps implements LocationService {
  @override
  Future<GeoPoint> current() async => throw const LocationFailure('Chưa được cho phép lấy vị trí');
}

class _Gps implements LocationService {
  @override
  Future<GeoPoint> current() async => const GeoPoint(10.85, 106.77);
}

Shop _shop(String id, double km, {double? rating, int count = 0, String? phone, String? cid}) => Shop(
      id: id,
      cid: cid,
      name: 'Cửa hàng $id',
      address: 'Địa chỉ $id',
      point: const GeoPoint(10.86, 106.77),
      distanceKm: km,
      rating: rating,
      ratingCount: count,
      phone: phone,
    );

Map<String, Object?> _shopJson(String id, double km, {double? rating, int count = 0, String? phone, Map<String, String>? hours}) => {
      'id': id, 'cid': null, 'name': 'Cửa hàng $id', 'address': 'Địa chỉ $id', 'lat': 10.86, 'lng': 106.77,
      'distanceKm': km, 'rating': rating, 'ratingCount': count, 'phone': phone, 'website': null, 'category': null,
      'openingHours': hours, 'thumbnailUrl': null, 'matched': ['Vật liệu xây dựng'],
    };

const _keywords = {
  'items': [
    {'id': 'vlxd', 'label': 'Vật liệu xây dựng', 'query': 'cửa hàng vật liệu xây dựng', 'default': true},
    {'id': 'gach', 'label': 'Gạch ốp lát', 'query': 'cửa hàng gạch ốp lát', 'default': true},
    {'id': 'son', 'label': 'Sơn', 'query': 'đại lý sơn', 'default': false},
  ],
};

void main() {
  group('C7 domain', () {
    test('Đánh giá cao: tiệm ≥ 5 lượt lên trước tiệm 1 lượt 5★, bằng sao thì nhiều lượt hơn trước, chưa có sao cuối', () {
      final items = [
        _shop('mot-luot', 0.5, rating: 5, count: 1),
        _shop('chua-sao', 0.2),
        _shop('nhieu', 2.0, rating: 4.8, count: 300),
        _shop('it-hon', 1.0, rating: 4.8, count: 40),
        _shop('thap', 0.3, rating: 3.9, count: 12),
      ];
      expect(sortShops(items, ShopSort.topRated).map((s) => s.id), ['nhieu', 'it-hon', 'thap', 'mot-luot', 'chua-sao']);
      expect(sortShops(items, ShopSort.nearest).map((s) => s.id), ['chua-sao', 'thap', 'mot-luot', 'it-hon', 'nhieu']);
    });

    test('chỉ đường: có cid → trang cửa hàng Google Maps, không có → chỉ đường tới toạ độ; giờ hôm nay theo thứ', () {
      expect(_shop('a', 1, cid: '123').mapsUri.toString(), 'https://www.google.com/maps?cid=123');
      expect(_shop('b', 1).mapsUri.toString(), contains('/maps/dir/?api=1&destination=10.86%2C106.77'));
      final s = Shop.fromJson(_shopJson('h', 1, hours: {'Thứ Hai': '07:00–17:00'}));
      expect(s.hoursOn(DateTime(2026, 12, 14)), '07:00–17:00'); // Thứ Hai
      expect(s.hoursOn(DateTime(2026, 12, 15)), isNull);
      expect(Shop.fromJson(_shopJson('x', 1)).hoursOn(DateTime(2026, 12, 14)), isNull);
    });

    test('tick sẵn: từ khoá đánh dấu default; file không đánh dấu từ nào → tick hết', () {
      const a = ShopKeyword(id: 'a', label: 'A', query: 'a', isDefault: true);
      const b = ShopKeyword(id: 'b', label: 'B', query: 'b');
      expect(ShopKeyword.defaultIds([a, b]), ['a']);
      expect(ShopKeyword.defaultIds([b]), ['b']);
    });

    test('đường dẫn tìm: từ khoá phân cách dấu phẩy, mỗi từ gõ thêm 1 tham số extra', () {
      final p = ShopsRepository.searchPath(const GeoPoint(10.85, 106.77), keywordIds: ['vlxd', 'gach'], extra: ['gỗ', 'sơn Dulux']);
      final u = Uri.parse(p);
      expect(u.path, '/v1/shops/search');
      expect(u.queryParametersAll, {
        'lat': ['10.85'], 'lng': ['106.77'], 'keywords': ['vlxd,gach'], 'extra': ['gỗ', 'sơn Dulux'],
      });
    });
  });

  testWidgets('không có GPS → tìm quanh dự án có toạ độ, tick hết từ khoá, thẻ chịu được thiếu SĐT / giờ / sao', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1600));
    final project = {
      'id': 'p1', 'name': 'Nhà anh Nam', 'address': 'Thủ Đức', 'status': 'surveying', 'region': 'ho-chi-minh',
      'location': {'lat': 10.85, 'lng': 106.77, 'addressText': 'Thủ Đức', 'source': 'map'},
    };
    final searchPath = ShopsRepository.searchPath(const GeoPoint(10.85, 106.77), keywordIds: ['vlxd', 'gach']);
    await bootWithFakeApi({
      'GET /v1/shops/keywords': (_) => _keywords,
      'GET /v1/projects': (_) => {'items': [project]},
      'GET $searchPath': (_) => {
            'provider': 'fake',
            'center': {'lat': 10.85, 'lng': 106.77},
            'radiusKm': 15,
            'truncated': 3,
            'items': [
              _shopJson('gan', 0.35, phone: '+84 939 864 621', rating: 4.9, count: 20),
              _shopJson('xa', 2.4),
            ],
            'failed': [],
          },
    }, signIn: false);
    await t.pumpWidget(uiApp(ShopsScreen(location: _NoGps(), now: () => DateTime(2026, 12, 14))));
    await t.pumpAndSettle();

    expect(find.text('Tìm quanh: Dự án: Nhà anh Nam'), findsOneWidget);
    expect(find.textContaining('Chưa được cho phép lấy vị trí'), findsOneWidget);
    expect(t.widget<FilterChip>(find.byKey(const Key('kw-vlxd'))).selected, isTrue);
    expect(t.widget<FilterChip>(find.byKey(const Key('kw-gach'))).selected, isTrue);
    expect(t.widget<FilterChip>(find.byKey(const Key('kw-son'))).selected, isFalse);
    expect(find.text('2 cửa hàng trong 15 km'), findsOneWidget);
    expect(find.text('Chỉ hiện 2 tiệm gần nhất, ẩn 3 tiệm xa hơn.'), findsOneWidget);
    expect(find.text('350 m'), findsOneWidget);
    expect(find.text('2,4 km'), findsOneWidget);
    expect(find.text(' 4,9'), findsOneWidget);
    expect(find.text('Chưa có đánh giá'), findsOneWidget);
    expect(find.textContaining('Hôm nay'), findsNothing);
    expect(t.widget<ButtonStyleButton>(find.byKey(const Key('call-xa'))).onPressed, isNull);
    expect(t.widget<ButtonStyleButton>(find.byKey(const Key('call-gan'))).onPressed, isNotNull);
    expect(find.text('Không có SĐT'), findsOneWidget);
  });

  testWidgets('GPS có: bỏ tick 1 từ khoá + gõ thêm → gửi đúng tham số; lỗi gateway hiện thông điệp', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1600));
    final first = ShopsRepository.searchPath(const GeoPoint(10.85, 106.77), keywordIds: ['vlxd', 'gach']);
    final second = ShopsRepository.searchPath(const GeoPoint(10.85, 106.77), keywordIds: ['vlxd'], extra: ['gỗ công nghiệp']);
    final api = await bootWithFakeApi({
      'GET /v1/shops/keywords': (_) => _keywords,
      'GET /v1/projects': (_) => {'items': []},
      'GET $first': (_) => {'provider': 'fake', 'center': {'lat': 10.85, 'lng': 106.77}, 'items': [], 'failed': []},
      'GET $second': (_) => {
            'provider': 'fake',
            'center': {'lat': 10.85, 'lng': 106.77},
            'items': [_shopJson('go', 1.2)],
            'failed': [
              {'query': 'gỗ công nghiệp', 'labels': ['gỗ công nghiệp'], 'message': 'Serper trả 500'},
            ],
          },
    }, signIn: false);
    await t.pumpWidget(uiApp(ShopsScreen(location: _Gps())));
    await t.pumpAndSettle();
    expect(find.text('Tìm quanh: Vị trí hiện tại'), findsOneWidget);
    expect(find.textContaining('Không có cửa hàng nào'), findsOneWidget);

    await t.tap(find.byKey(const Key('kw-gach')));
    await t.enterText(find.byKey(const Key('shops-extra')), '  gỗ   công nghiệp ');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.text('Tìm (2 từ khoá)'), findsOneWidget);
    await t.tap(find.byKey(const Key('shops-search')));
    await t.pumpAndSettle();
    expect(find.text('1 cửa hàng'), findsOneWidget); // gateway cũ không trả radiusKm → không ghi bán kính
    expect(find.textContaining('Không tìm được: gỗ công nghiệp'), findsOneWidget);
    expect(api.writes, isEmpty);
  });
}
