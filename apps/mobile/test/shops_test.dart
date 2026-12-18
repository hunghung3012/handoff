import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/core/di/injector.dart';
import 'package:handoff_mobile/src/core/maps/maps.dart';
import 'package:handoff_mobile/src/features/catalog/domain/material.dart';
import 'package:handoff_mobile/src/features/catalog/presentation/material_form_dialog.dart';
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

const _week = ['Thứ 2', 'Thứ 3', 'Thứ 4', 'Thứ 5', 'Thứ 6', 'Thứ 7', 'Chủ nhật'];

/// Giờ đã chuẩn hoá như gateway trả: hôm nay = Thứ 6.
Map<String, Object?> _hours({required bool openNow, String today = '06:00–17:00'}) => {
      'openNow': openNow,
      'todayHours': today,
      'weeklyHours': [
        for (final (i, d) in _week.indexed)
          {'day': d, 'hours': i == 6 ? 'Đóng cửa' : (i == 4 ? today : '06:00–17:00'), 'isToday': i == 4},
      ],
    };

Map<String, Object?> _shopJson(String id, double km, {double? rating, int count = 0, String? phone, Map<String, Object?>? hours}) => {
      'id': id, 'cid': null, 'name': 'Cửa hàng $id', 'address': 'Địa chỉ $id', 'lat': 10.86, 'lng': 106.77,
      'distanceKm': km, 'rating': rating, 'ratingCount': count, 'phone': phone, 'website': null, 'category': null,
      'thumbnailUrl': null, 'matched': ['Vật liệu xây dựng'], ...?hours,
    };

const _keywords = {
  'items': [
    {'id': 'vlxd', 'label': 'Vật liệu xây dựng', 'query': 'cửa hàng vật liệu xây dựng', 'default': true},
    {'id': 'gach', 'label': 'Gạch ốp lát', 'query': 'cửa hàng gạch ốp lát', 'default': true},
    {'id': 'son', 'label': 'Sơn', 'query': 'đại lý sơn', 'default': false, 'category': 'son-noi-that'},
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
      final s = Shop.fromJson(_shopJson('h', 1, hours: _hours(openNow: true)));
      expect(s.weeklyHours!.map((d) => d.day), _week);
      expect(s.weeklyHours!.singleWhere((d) => d.isToday).day, 'Thứ 6');
      expect((s.openNow, s.todayHours), (true, '06:00–17:00'));
      expect(Shop.fromJson(_shopJson('x', 1)).weeklyHours, isNull);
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
      'GET /v1/me/saved-shops': (_) => {'items': []},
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
    await t.pumpWidget(uiApp(ShopsScreen(location: _NoGps())));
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
    expect(find.text('Chưa có thông tin giờ mở cửa'), findsNWidgets(2));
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
      'GET /v1/me/saved-shops': (_) => {'items': []},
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
    expect(api.writes, isEmpty); // tìm là GET, không xoá cache đọc
  });

  group('C7 đại lý đã lưu + nhập vật liệu từ tiệm', () {
    Map<String, Object?> saved(String id, String placeKey, String name, {String? note}) => {
          'id': id, 'contractorId': 'tho1', 'provider': 'serper', 'placeKey': placeKey, 'name': name,
          'address': 'Địa chỉ $name', 'lat': 10.86, 'lng': 106.77, 'phone': '+84 90 000 0000', 'rating': 4.5,
          'ratingCount': 9, 'note': ?note, 'createdAt': '2026-12-18T00:00:00Z',
        };
    const cats = {
      'items': [
        {'id': 'gach-lat-nen', 'name': 'Gạch lát nền', 'unit': 'm2', 'resourceId': 'tile_floor'},
        {'id': 'son-noi-that', 'name': 'Sơn phủ nội thất', 'unit': 'lít', 'resourceId': 'paint_interior'},
      ],
    };

    testWidgets('lưu / bỏ lưu từ thẻ kết quả, tab Đã lưu có ghi chú, nhập vật liệu điền sẵn tiệm + nhóm theo từ khoá', (t) async {
      await t.binding.setSurfaceSize(const Size(500, 1800));
      final path = ShopsRepository.searchPath(const GeoPoint(10.85, 106.77), keywordIds: ['vlxd', 'gach']);
      Object? posted;
      Object? material;
      final api = await bootWithFakeApi({
        'GET /v1/shops/keywords': (_) => _keywords,
        'GET /v1/me/saved-shops': (_) => {'items': [saved('s1', 'quen', 'Tiệm quen', note: 'anh Hùng, CK 5%')]},
        'GET /v1/projects': (_) => {'items': []},
        'GET /v1/catalog/categories': (_) => cats,
        'POST /v1/me/saved-shops': (b) {
          posted = b;
          return saved('s2', 'hung-phat', 'Cửa hàng hung-phat');
        },
        'DELETE /v1/me/saved-shops/s1': (_) => null,
        'POST /v1/me/materials': (b) {
          material = b;
          return {'id': 'm1', 'categoryId': 'son-noi-that', 'name': 'Dulux 5in1', 'unit': 'lít', 'unitPriceVnd': 185000};
        },
        'GET $path': (_) => {
              'provider': 'fake',
              'center': {'lat': 10.85, 'lng': 106.77},
              'items': [
                {..._shopJson('hung-phat', 0.4, phone: '+84 939 864 621'), 'matched': ['Sơn']},
                _shopJson('quen', 0.9),
              ],
              'failed': [],
            },
      }, signIn: false);
      await t.pumpWidget(uiApp(ShopsScreen(location: _Gps())));
      await t.pumpAndSettle();

      Icon icon(String id) => t.widget<Icon>(find.descendant(of: find.byKey(Key('save-$id')), matching: find.byType(Icon)));
      expect(icon('quen').icon, Icons.bookmark);
      expect(icon('hung-phat').icon, Icons.bookmark_border);
      await t.tap(find.byKey(const Key('save-hung-phat')));
      await t.pumpAndSettle();
      expect(posted, containsPair('placeKey', 'hung-phat'));
      expect((posted! as Map)['phone'], '+84 939 864 621');
      expect(icon('hung-phat').icon, Icons.bookmark);
      expect(find.text('Đã lưu (2)'), findsOneWidget);

      // Nhập vật liệu: tiệm tìm ra bằng từ khoá "Sơn" → nhóm Sơn phủ nội thất, nhà cung cấp = tên tiệm.
      await t.tap(find.byKey(const Key('add-material-hung-phat')));
      await t.pumpAndSettle();
      expect(find.text('Thêm vật liệu'), findsOneWidget);
      expect(find.text('Sơn phủ nội thất'), findsOneWidget);
      expect(t.widget<TextField>(find.byKey(const Key('mm-supplier'))).controller!.text, 'Cửa hàng hung-phat');
      await t.enterText(find.byKey(const Key('mm-name')), 'Dulux 5in1');
      await t.enterText(find.byKey(const Key('mm-price')), '185.000');
      await t.tap(find.text('Lưu'));
      await t.pumpAndSettle();
      expect(material, {
        'categoryId': 'son-noi-that', 'name': 'Dulux 5in1', 'unitPriceVnd': 185000,
        'note': 'SĐT +84 939 864 621 · Địa chỉ hung-phat', 'supplier': 'Cửa hàng hung-phat',
      });

      // Tab Đã lưu: ghi chú riêng, bỏ lưu có hỏi lại.
      await t.tap(find.text('Đã lưu (2)'));
      await t.pumpAndSettle();
      expect(find.text('Ghi chú: anh Hùng, CK 5%'), findsOneWidget);
      expect(find.text('Tiệm quen'), findsOneWidget);
      await t.tap(find.byKey(const Key('save-quen')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('unsave-ok')));
      await t.pumpAndSettle();
      expect(find.text('Tiệm quen'), findsNothing);
      expect(api.writes, contains('DELETE /v1/me/saved-shops/s1'));
    });

    testWidgets('form vật liệu: chọn nhà cung cấp từ đại lý đã lưu, ghi chú trống thì điền liên hệ', (t) async {
      await t.binding.setSurfaceSize(const Size(500, 1400));
      await bootWithFakeApi({
        'GET /v1/me/saved-shops': (_) => {'items': [saved('s1', 'quen', 'Trung tâm pha màu Hùng Phát')]},
      }, signIn: false);
      final cats0 = [for (final c in cats['items']!) MaterialCategory.fromJson(c)];
      await t.pumpWidget(uiApp(Builder(builder: (ctx) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showDialog<bool>(context: ctx, builder: (_) => MaterialFormDialog(repo: getIt(), categories: cats0)),
                child: const Text('mở'),
              ),
            ),
          ))));
      await t.tap(find.text('mở'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('mm-pick-shop')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('saved-shop-s1')));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(find.byKey(const Key('mm-supplier'))).controller!.text, 'Trung tâm pha màu Hùng Phát');
      expect(find.text('SĐT +84 90 000 0000 · Địa chỉ Trung tâm pha màu Hùng Phát'), findsOneWidget);
    });
  });

  testWidgets('giờ mở cửa: thu gọn chấm xanh / đỏ, bấm cả dòng xổ lịch Thứ 2 → CN, hôm nay tô đậm', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1400));
    Widget card(Map<String, Object?> j) => uiApp(Scaffold(body: ListView(children: [ShopCard(shop: Shop.fromJson(j))])));

    await t.pumpWidget(card(_shopJson('mo', 1, hours: _hours(openNow: true))));
    expect(find.text('Đang mở · Hôm nay: 06:00–17:00', findRichText: true), findsOneWidget);
    expect(find.byKey(const Key('week-mo')), findsNothing);
    await t.tap(find.text('Đang mở · Hôm nay: 06:00–17:00', findRichText: true));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('week-mo')), findsOneWidget);
    final days = t.widgetList<Text>(find.descendant(of: find.byKey(const Key('week-mo')), matching: find.byType(Text))).map((x) => x.data).toList();
    expect(days, [
      'Thứ 2', '06:00–17:00', 'Thứ 3', '06:00–17:00', 'Thứ 4', '06:00–17:00', 'Thứ 5', '06:00–17:00',
      'Thứ 6 (Hôm nay)', '06:00–17:00', 'Thứ 7', '06:00–17:00', 'Chủ nhật', 'Đóng cửa',
    ]);
    expect(t.widget<Text>(find.text('Thứ 6 (Hôm nay)')).style!.fontWeight, FontWeight.w700);
    expect(t.widget<Text>(find.text('Thứ 2')).style!.fontWeight, FontWeight.w400);
    await t.tap(find.byKey(const Key('hours-mo')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('week-mo')), findsNothing);

    await t.pumpWidget(card(_shopJson('dong', 1, hours: _hours(openNow: false))));
    expect(find.text('Đã đóng · Hôm nay: 06:00–17:00', findRichText: true), findsOneWidget);
    await t.pumpWidget(card(_shopJson('cn', 1, hours: _hours(openNow: false, today: 'Đóng cửa'))));
    expect(find.text('Đã đóng cửa hôm nay', findRichText: true), findsOneWidget);
    await t.pumpWidget(card(_shopJson('ca', 1, hours: _hours(openNow: true, today: 'Mở cửa cả ngày'))));
    expect(find.text('Đang mở · Mở cửa cả ngày', findRichText: true), findsOneWidget);
    await t.pumpWidget(card(_shopJson('none', 1)));
    expect(find.text('Chưa có thông tin giờ mở cửa'), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_arrow_down), findsNothing);
  });
}
