import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/core/di/injector.dart';
import 'package:handoff_mobile/src/features/catalog/presentation/materials_tab.dart';
import 'package:handoff_mobile/src/features/market/domain/market.dart';
import 'package:handoff_mobile/src/features/market/presentation/market_item_view.dart';
import 'package:handoff_mobile/src/features/market/presentation/market_screen.dart';

import 'helpers/fake_api.dart';
import 'helpers/ui.dart';

Map<String, Object?> _item(String id, String title, int price, String seller,
        {String? marketplace, String? soldBy, String? spec, int? perM2, String category = 'khac'}) => {
      'id': id, 'title': title, 'priceVnd': price, 'seller': seller, 'imageUrl': null, 'marketplace': marketplace,
      'category': category, 'soldBy': soldBy, 'unitClear': soldBy != null, 'spec': spec, 'pricePerM2': perM2,
      'unitPrices': {?soldBy: price, 'm2': ?perM2},
    };

final _items = [
  _item('1', 'Tấm PVC trắng 1,22x2,44m', 345000, 'Shopee', marketplace: 'shopee', soldBy: 'tấm', spec: '1,22 × 2,44 m', perM2: 115900),
  _item('2', 'Tấm ốp PVC vân đá VD319', 105000, 'suanhabaochau.com'),
  _item('3', 'Tấm nhựa ốp tường 1220x2440x2.6mm', 320000, 'Trí Dũng', soldBy: 'tấm', spec: '1,22 × 2,44 m · dày 2,6 mm', perM2: 107500),
  _item('4', 'Tấm dán 30x60cm', 15000, 'Lazada Vietnam', marketplace: 'lazada', soldBy: 'tấm', spec: '30 × 60 cm', perM2: 83300),
  _item('5', 'Keo dán gạch 25kg', 250000, 'Tiki', marketplace: 'tiki', soldBy: 'bao', spec: '25 kg', category: 'keo-dan-gach'),
];

Routes _routes({List<Object?>? items, void Function(Object? body)? onSearch, void Function(Object? body)? onSave}) => {
  '/v1/market/config': (_) => {
    'groups': [
      for (final g in ['Gạch', 'Sơn', 'Keo', 'Sàn gỗ']) {'id': g, 'label': g, 'query': 'từ khoá $g'},
    ],
    'marketplaces': [{'id': 'shopee', 'label': 'Shopee'}, {'id': 'lazada', 'label': 'Lazada'}],
  },
  '/v1/market/recent': (_) => {'items': [{'query': 'sàn gỗ 12 mm', 'searchedAt': '2026-12-23T05:00:00Z'}]},
  'POST /v1/market/search': (b) {
    onSearch?.call(b);
    return {
      'query': (b as Map)['q'], 'searchedAt': '2026-12-24T05:00:00Z', 'items': items ?? _items,
      'referenceRange': {'min': 320000, 'max': 399000, 'soldBy': 'tấm', 'spec': '1,22 × 2,44 m', 'sellers': 4},
    };
  },
  '/v1/catalog/categories': (_) => {
    'items': [
      {'id': 'gach-lat-nen', 'name': 'Gạch lát nền', 'unit': 'm2', 'resourceId': 'tile_floor'},
      {'id': 'khac', 'name': 'Khác', 'unit': 'cái', 'keepUnit': true},
    ],
  },
  'GET /v1/me/materials': (_) => {'items': <Object?>[]},
  'POST /v1/me/materials': (b) {
    onSave?.call(b);
    return {'id': 'm1', 'categoryId': 'khac', 'name': (b as Map)['name'], 'unit': b['unit'] ?? 'm2', 'unitPriceVnd': b['unitPriceVnd'], 'custom': true};
  },
};

Future<FakeApi> _boot(WidgetTester t, Routes routes, {Size size = const Size(400, 1600)}) async {
  final api = await bootWithFakeApi(routes, signIn: false);
  t.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(uiApp(const Scaffold(body: MarketScreen())));
  await t.pumpAndSettle();
  return api;
}

Future<void> _tap(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.tap(find.byKey(Key(key)));
  await t.pumpAndSettle();
}

Future<void> _pick(WidgetTester t, String menu, String option) async {
  await _tap(t, 'market-menu-$menu');
  await t.tap(find.descendant(of: find.byKey(const Key('market-panel')), matching: find.text(option)));
  await t.pumpAndSettle();
}

List<String> _shown(WidgetTester t) => [
  for (final e in find.byWidgetPredicate((w) => w is InkWell && '${w.key}'.contains('market-item-')).evaluate())
    RegExp(r'market-item-(\w+)').firstMatch('${e.widget.key}')![1]!,
];

String _count(WidgetTester t) => t.widget<Text>(find.byKey(const Key('market-count'))).data!;

void main() {
  test('tìm tỉnh không dấu, đủ 34 tỉnh, tỉnh của thợ lên đầu', () {
    expect(kProvinces.toSet(), hasLength(34));
    expect(searchProvinces('').first, 'Đà Nẵng');
    expect(searchProvinces('hue'), ['Huế']);
    expect(searchProvinces('da nang'), ['Đà Nẵng']);
    expect(searchProvinces('ho chi minh'), ['TP. Hồ Chí Minh']);
    expect(searchProvinces('zzz'), isEmpty);
  });

  test('lọc: Tiki tính là sàn; so giá shop ghi; món chưa rõ đơn vị tách riêng', () {
    final items = [for (final x in _items) MarketItem.fromJson(x)];
    ids(MarketFilter f) => [for (final x in f.apply(items).clear) x.id, '|', for (final x in f.apply(items).unclear) x.id].join();
    expect(ids(const MarketFilter()), '4531|2');
    expect(ids(const MarketFilter(descending: true)), '1354|2');
    expect(ids(const MarketFilter(source: MarketSource.marketplace)), '451|');
    expect(ids(const MarketFilter(source: MarketSource.shop)), '3|2');
    expect(ids(const MarketFilter(min: 100000, max: 200000)), '|2'); // tấm 320.000 đ (107.500 đ/m²) bị ẩn
    final f = const MarketFilter().withSource(MarketSource.marketplace).withMarketplace('shopee');
    expect(ids(f), '1|');
    expect(f.withSource(MarketSource.all).marketplace, isNull);
  });

  testWidgets('màn đầu: gõ chữ không tìm; bấm Tìm, Enter, nhóm, tìm gần đây = đúng 1 lần gọi', (t) async {
    final q = <Object?>[];
    await _boot(t, _routes(onSearch: (b) => q.add((b as Map)['q'])));
    expect(find.text('Nhóm phổ biến'), findsOneWidget);
    expect(find.text('23/12'), findsOneWidget);
    await t.enterText(find.byKey(const Key('market-q')), 'tấm nhựa');
    await t.pump(const Duration(seconds: 2));
    expect(q, isEmpty);
    await _tap(t, 'market-search');
    expect(q, ['tấm nhựa']);
    await t.enterText(find.byKey(const Key('market-q')), 'keo');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    expect(q, ['tấm nhựa', 'keo']);
    await _tap(t, 'market-clear');
    await t.tap(find.text('sàn gỗ 12 mm'));
    await t.pumpAndSettle();
    await _tap(t, 'market-clear');
    await _tap(t, 'market-group-Sơn');
    expect(q, ['tấm nhựa', 'keo', 'sàn gỗ 12 mm', 'từ khoá Sơn']);
  });

  testWidgets('kết quả: khung giá, ≈ đ/m², món chưa rõ nằm cuối; lọc không gọi lại và không đổi khung giá', (t) async {
    final api = await _boot(t, _routes());
    await _tap(t, 'market-group-Gạch');
    expect(find.textContaining('320.000 – 399.000 đ/tấm'), findsOneWidget);
    expect(find.text('Giá tham khảo từ 4 nơi bán · cập nhật 24/12'), findsOneWidget);
    expect(find.text('≈ 107.500 đ/m² · Trí Dũng'), findsOneWidget);
    expect(_shown(t), ['4', '5', '3', '1', '2']);
    expect(find.byKey(const Key('market-unclear')), findsOneWidget);

    // Nút Sàn chỉ có khi Nguồn = Sàn TMĐT.
    expect(find.byKey(const Key('market-menu-marketplace')), findsNothing);
    await _pick(t, 'source', 'Sàn TMĐT');
    expect(find.text('Sàn: Tất cả'), findsOneWidget);
    expect(_shown(t), ['4', '5', '1']);
    await _pick(t, 'marketplace', 'Shopee');
    expect(_shown(t), ['1']);
    expect(_count(t), '1 món');
    await _pick(t, 'source', 'Tiệm');
    expect(find.byKey(const Key('market-menu-marketplace')), findsNothing);
    expect(_shown(t), ['3', '2']);
    await _pick(t, 'source', 'Sàn TMĐT');
    expect(find.text('Sàn: Tất cả'), findsOneWidget);
    await _pick(t, 'sort', 'Giá giảm dần');
    expect(_shown(t), ['1', '5', '4']);
    await _tap(t, 'market-reset');
    expect(_shown(t), ['4', '5', '3', '1', '2']);

    // Mỗi lúc chỉ mở 1 danh sách.
    await _tap(t, 'market-menu-source');
    await _tap(t, 'market-menu-sort');
    expect(find.byKey(const Key('market-panel')), findsOneWidget);
    expect(find.text('Tiệm'), findsNothing);
    await _tap(t, 'market-menu-sort');

    expect(find.textContaining('320.000 – 399.000 đ/tấm'), findsOneWidget);
    expect(api.writes.where((w) => w.contains('market/search')), hasLength(1));
  });

  testWidgets('khoảng giá: tự chấm hàng nghìn, Từ > Đến báo lỗi, 100–200 nghìn ẩn tấm 320.000 đ', (t) async {
    await _boot(t, _routes());
    await _tap(t, 'market-group-Gạch');
    await _tap(t, 'market-menu-price');
    await t.enterText(find.byKey(const Key('market-from')), '300000');
    await t.enterText(find.byKey(const Key('market-to')), '200000');
    await t.pump();
    expect(find.text('300.000'), findsOneWidget);
    expect(find.text('Từ đang lớn hơn Đến'), findsOneWidget);
    await t.enterText(find.byKey(const Key('market-from')), '100000');
    await t.pump();
    await _tap(t, 'market-price-done');
    expect(find.text('100.000 – 200.000'), findsOneWidget);
    expect(_shown(t), ['2']);
    await _tap(t, 'market-menu-price');
    await t.enterText(find.byKey(const Key('market-to')), '100001');
    await t.pump();
    await _tap(t, 'market-price-done');
    expect(find.text('Không có món nào khớp bộ lọc'), findsOneWidget);
  });

  testWidgets('chọn tỉnh chỉ đổi giao diện', (t) async {
    await _boot(t, _routes());
    await _tap(t, 'market-group-Gạch');
    final before = _shown(t);
    await _tap(t, 'market-menu-province');
    expect(find.text('nơi của bạn'), findsOneWidget);
    await t.enterText(find.byKey(const Key('market-province-q')), 'hue');
    await t.pump();
    await t.tap(find.text('Huế'));
    await t.pumpAndSettle();
    expect(find.text('✓ Huế'), findsOneWidget);
    expect(_shown(t), before);
  });

  testWidgets('lỗi giữ từ khoá và có Thử lại; không ra món thì gợi ý nhóm', (t) async {
    final routes = _routes(items: []);
    final search = routes.remove('POST /v1/market/search')!;
    await _boot(t, routes);
    await t.enterText(find.byKey(const Key('market-q')), 'gạch lạ');
    await _tap(t, 'market-search');
    expect(find.text('gạch lạ'), findsOneWidget);
    routes['POST /v1/market/search'] = search;
    await _tap(t, 'market-retry');
    expect(find.text('Không tìm thấy, thử tên khác'), findsOneWidget);
    expect(find.text('Nhóm phổ biến'), findsOneWidget);
  });

  testWidgets('lưu: điền giá đúng đơn vị đang chọn, đổi nhóm đổi giá, gửi via = market', (t) async {
    Object? saved;
    await _boot(t, _routes(onSave: (b) => saved = b));
    await _tap(t, 'market-group-Gạch');
    await _tap(t, 'market-save-3');
    price() => t.widget<TextField>(find.byKey(const Key('mm-price'))).controller!.text;
    expect(price(), '320000');
    expect(find.text('Giá (đ/tấm, chưa VAT)'), findsOneWidget);
    // Sang nhóm tính theo m²: không được giữ giá 1 tấm.
    await t.tap(find.textContaining('Khác').first);
    await t.pumpAndSettle();
    await t.tap(find.text('Gạch lát nền').last);
    await t.pumpAndSettle();
    expect(price(), '107500');
    await t.tap(find.text('Lưu'));
    await t.pumpAndSettle();
    expect(saved, allOf(
      containsPair('via', 'market'), containsPair('unitPriceVnd', 107500), containsPair('supplier', 'Trí Dũng'),
      containsPair('quotedAt', '2026-12-24'), containsPair('spec', '1,22 × 2,44 m · dày 2,6 mm'),
    ));
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('món chưa rõ đơn vị: để trống giá, không cho lưu khi chưa nhập', (t) async {
    final api = await _boot(t, _routes());
    await _tap(t, 'market-group-Gạch');
    await _tap(t, 'market-save-2');
    expect(t.widget<TextField>(find.byKey(const Key('mm-price'))).controller!.text, '');
    expect(find.textContaining('Shop ghi 105.000 đ, chưa rõ'), findsOneWidget);
    await t.tap(find.text('Lưu'));
    await t.pumpAndSettle();
    expect(find.text('Cần tên và giá > 0'), findsOneWidget);
    expect(api.writes, isNot(contains('POST /v1/me/materials')));
  });

  testWidgets('chi tiết: đủ thông tin, link Google gồm tên và nơi bán; quay lại không tìm lại', (t) async {
    final api = await _boot(t, _routes());
    await _tap(t, 'market-group-Gạch');
    await _tap(t, 'market-item-3');
    expect(find.text('≈ 107.500 đ/m²'), findsOneWidget);
    expect(find.text('Tiệm'), findsOneWidget);
    expect(find.byKey(const Key('market-detail-save')), findsOneWidget);
    expect(MarketDetailScreen.googleUri(MarketItem.fromJson(_items[2])).queryParameters['q'],
        'Tấm nhựa ốp tường 1220x2440x2.6mm Trí Dũng');
    await t.tap(find.byTooltip('Quay lại'));
    await t.pumpAndSettle();
    expect(_count(t), '5 món');
    expect(api.writes, hasLength(1));
  });

  for (final w in [400.0, 1400.0]) {
    testWidgets('tab Vật tư rộng $w: 4 mục đúng thứ tự, Thị trường không tràn', (t) async {
      await bootWithFakeApi(_routes(), signIn: false);
      t.view
        ..physicalSize = Size(w, 900)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(uiApp(const MaterialsTab()));
      await t.pumpAndSettle();
      expect([for (final s in MaterialsSection.values) s.label], ['Của tôi', 'Thị trường', 'Sở XD', 'Cửa hàng']);
      expect(find.byType(MarketScreen), findsNothing);
      await t.tap(find.text('Thị trường'));
      await t.pumpAndSettle();
      await _tap(t, 'market-group-Gạch');
      for (final m in ['source', 'price', 'province', 'sort']) {
        await _tap(t, 'market-menu-$m');
      }
      expect(t.takeException(), isNull);
      expect(getIt.isRegistered<BackgroundTasks>(), isTrue);
    });
  }
}
