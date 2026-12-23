import 'dart:typed_data';

import 'package:dio/dio.dart' show CancelToken;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/core/di/injector.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/catalog/data/catalog_repository.dart';
import 'package:handoff_mobile/src/features/catalog/domain/material.dart';
import 'package:handoff_mobile/src/features/catalog/domain/material_import.dart';
import 'package:handoff_mobile/src/features/catalog/presentation/material_picker_screen.dart';

const _tile = MaterialCategory(
  id: 'gach-lat-nen', name: 'Gạch lát nền', unit: 'm2', resourceId: 'tile_floor',
  brands: ['NPG Hưng Yên'], sizes: ['600x600 mm', '800x800 mm'], groupPrice: PriceRange(180000, 260000, 450000),
);
const _wall = MaterialCategory(id: 'gach-op-tuong', name: 'Gạch ốp tường', unit: 'm2', resourceId: 'tile_wall');

MaterialItem _m(String id, String name, {int? price = 158000, bool verified = true, bool custom = false, String? brand, String? size}) =>
    MaterialItem(
      id: id, categoryId: 'gach-lat-nen', name: name, unit: 'm2', unitPrice: price, custom: custom,
      selectable: price != null, verified: verified, brand: brand, sizeLabel: size,
      sourceLabel: custom ? 'Giá thợ nhập' : 'Công bố giá 03.02/2026/CBGVL-SXD, tr. 66',
      issues: verified ? const [] : const ["Đơn vị ghi '600x600', đã giả định giá theo m²"],
      conversion: 'Giá công bố 158.000 đ/m2',
    );

/// Repository giả: ghi lại bộ lọc đã gửi, trả 3 sản phẩm / trang (tổng 4) + 1 vật liệu của thợ.
class _FakeRepo implements CatalogRepository {
  String? savedCategory;
  @override
  Future<Result<MaterialDetail>> materialDetail(String id) async => throw UnimplementedError();
  final queries = <(MaterialFilter, int)>[];
  final all = [
    _m('a', 'Gạch lát ceramic 60*60 cm', brand: 'NPG Hưng Yên', size: '600x600 mm'),
    _m('b', 'Gạch Granite 80*80', price: 285000, size: '800x800 mm'),
    _m('c', 'Gạch lát Ceramic in KTS', price: 352800, verified: false, size: '600x600 mm'),
    _m('d', 'Gạch bán theo hộp', price: null),
  ];

  @override
  Future<Result<List<MaterialCategory>>> categories({String? region}) async => const Ok([_tile, _wall]);

  @override
  Future<Result<MaterialSearchResult>> search(MaterialFilter f, {int page = 1, int pageSize = 20}) async {
    queries.add((f, page));
    final hits = all.where((m) => f.size == null || m.sizeLabel == f.size).toList();
    return Ok(MaterialSearchResult(
      items: hits.skip((page - 1) * 3).take(3).toList(),
      mine: [_m('mine-1', 'Gạch Viglacera đại lý', price: 210000, custom: true, verified: false)],
      total: hits.length,
      page: page,
    ));
  }

  @override
  Future<Result<Json>> detail(String id) async =>
      const Ok({'document': {'title': 'Bảng công bố giá quý III/2026', 'issuedOn': '2026-10-15T00:00:00Z'}});

  @override
  Future<Result<List<MaterialItem>>> mine() async => const Ok([]);
  @override
  Future<Result<void>> deleteMine(String id) async => const Ok(null);
  @override
  Future<Result<MaterialItem>> saveMine({String? id, required String categoryId, required String name, String? brand, String? spec, required int unitPriceVnd, String? note, String? code, String? color, String? origin, String? supplier, String? quotedAt, String? fromCatalogId, String? unit, String? via}) async {
    savedCategory = categoryId;
    return Ok(MaterialItem(id: 'created', categoryId: categoryId, name: name, unit: 'm2', unitPrice: unitPriceVnd,
      custom: true, selectable: true, verified: false, sourceLabel: 'Giá thợ nhập'));
  }
  @override
  Future<Result<Uint8List>> importTemplate() async => throw UnimplementedError();
  @override
  Future<Result<ImportSession>> startImport(String mode, Uint8List bytes, String filename, {void Function(double)? onProgress}) async =>
      throw UnimplementedError();
  @override
  Future<Result<ImportSession>> importSession(String id) async => throw UnimplementedError();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
  @override
  Future<Result<ImportSource>> importSource(String id) async => throw UnimplementedError();
  @override
  Future<Result<ImportSession>> sendImportMessage(String id, String text) async => throw UnimplementedError();
  @override
  Future<Result<ImportResult>> commitImport(String id, {List<String> skipRefs = const []}) async => throw UnimplementedError();
  @override
  Future<Result<MaterialItem>> uploadPhoto(String id, Uint8List bytes, String filename, {void Function(double)? onProgress, CancelToken? cancelToken}) async =>
      throw UnimplementedError();
}

Future<(_FakeRepo, MaterialItem? Function())> _open(WidgetTester t) async {
  final repo = _FakeRepo();
  MaterialItem? picked;
  await t.binding.setSurfaceSize(const Size(900, 1400));
  await t.pumpWidget(MaterialApp(
    home: Builder(
      builder: (ctx) => TextButton(
        onPressed: () async => picked = await Navigator.of(ctx).push<MaterialItem>(MaterialPageRoute(
          builder: (_) => MaterialPickerScreen(resourceId: 'tile_floor', title: 'P1 · Sàn', repo: repo, tasks: BackgroundTasks(), debounce: Duration.zero),
        )),
        child: const Text('mở'),
      ),
    ),
  ));
  await t.tap(find.text('mở'));
  await t.pumpAndSettle();
  return (repo, () => picked);
}

void main() {
  testWidgets('C2 · lọc theo categoryId dù mã tài nguyên TT38 khác mã đại diện', (t) async {
    await t.binding.setSurfaceSize(const Size(400, 810));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final repo = _FakeRepo();
    await t.pumpWidget(MaterialApp(home: MaterialPickerScreen(
      categoryId: _tile.id, repo: repo, tasks: BackgroundTasks(),
    )));
    await t.pumpAndSettle();
    expect(repo.queries.single.$1.category, _tile.id);
    expect(repo.queries.single.$1.resourceId, isNull);
    expect(find.byKey(const Key('filter-category')), findsNothing);
    expect(find.textContaining('đ/m²'), findsWidgets);
  });

  setUpAll(() {
    if (!getIt.isRegistered<BackgroundTasks>()) getIt.registerSingleton(BackgroundTasks());
  });

  testWidgets('C6 [5]: thêm vật liệu mới trả ngay về màn gọi', (t) async {
    final (repo, picked) = await _open(t);
    await t.ensureVisible(find.byKey(const Key('picker-add-material')));
    await t.tap(find.byKey(const Key('picker-add-material')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('mm-name')), 'Gạch mới');
    await t.enterText(find.byKey(const Key('mm-price')), '180000');
    await t.tap(find.text('Lưu'));
    await t.pumpAndSettle();
    expect(repo.savedCategory, _tile.id);
    expect(picked()?.id, 'created');
  });

  testWidgets('hiện vật liệu của thợ + sản phẩm công bố, nhãn nguồn, cờ chưa kiểm chứng, giá nhóm; tải thêm', (t) async {
    final (repo, _) = await _open(t);
    expect(repo.queries.first.$1.resourceId, 'tile_floor');
    expect(find.text('Vật liệu của tôi (giá thợ nhập)'), findsOneWidget);
    expect(find.text('Gạch Viglacera đại lý'), findsOneWidget);
    expect(find.text('Công bố giá Sở XD Đà Nẵng (4 sản phẩm)'), findsOneWidget);
    expect(find.text('Sở XD'), findsNWidgets(3));
    expect(find.text('Chưa kiểm chứng'), findsOneWidget);
    expect(find.textContaining('trung vị 260.000'), findsOneWidget);
    // Chỉ 1 nhóm thay được tile_floor → không hiện chọn nhóm, có lọc hãng / kích thước của nhóm đó.
    expect(find.byKey(const Key('filter-category')), findsNothing);
    expect(find.byKey(const Key('filter-size')), findsOneWidget);

    await t.tap(find.byKey(const Key('load-more')));
    await t.pumpAndSettle();
    expect(repo.queries.last.$2, 2);
    expect(find.text('Gạch bán theo hộp'), findsOneWidget);
    expect(find.text('Không chọn được'), findsOneWidget);
    expect(find.byKey(const Key('load-more')), findsNothing);
  });

  testWidgets('tìm kiếm + lọc kích thước + khoảng giá gửi đúng bộ lọc', (t) async {
    final (repo, _) = await _open(t);
    await t.enterText(find.byKey(const Key('material-search')), 'gach ceramic');
    await t.pumpAndSettle();
    expect(repo.queries.last.$1.q, 'gach ceramic');

    await t.tap(find.byKey(const Key('filter-size')));
    await t.pumpAndSettle();
    await t.tap(find.text('600x600 mm').last);
    await t.pumpAndSettle();
    expect(repo.queries.last.$1, const MaterialFilter(q: 'gach ceramic', size: '600x600 mm', resourceId: 'tile_floor'));
    expect(find.text('Gạch Granite 80*80'), findsNothing);

    await t.tap(find.byKey(const Key('filter-price')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('price-min')), '150.000');
    await t.enterText(find.byKey(const Key('price-max')), '300000');
    await t.tap(find.text('Áp dụng'));
    await t.pumpAndSettle();
    expect((repo.queries.last.$1.min, repo.queries.last.$1.max), (150000, 300000));
    expect(repo.queries.last.$1.toQuery(), {'q': 'gach ceramic', 'size': '600x600 mm', 'min': '150000', 'max': '300000', 'resourceId': 'tile_floor'});

    await t.tap(find.text('Xoá lọc'));
    await t.pumpAndSettle();
    expect(repo.queries.last.$1, const MaterialFilter(q: 'gach ceramic', resourceId: 'tile_floor'));
  });

  testWidgets('xem chi tiết (nguồn, văn bản, quy đổi, cờ) → Chọn trả về vật liệu; không quy đổi được thì không chọn', (t) async {
    final (_, picked) = await _open(t);
    await t.tap(find.text('Gạch lát Ceramic in KTS'));
    await t.pumpAndSettle();
    expect(find.textContaining('Công bố giá 03.02/2026/CBGVL-SXD, tr. 66'), findsOneWidget);
    expect(find.textContaining('Bảng công bố giá quý III/2026 (2026-10-15)'), findsOneWidget);
    expect(find.textContaining('giả định giá theo m²'), findsOneWidget);
    await t.tap(find.byKey(const Key('material-choose')));
    await t.pumpAndSettle();
    expect(picked()?.id, 'c');
    expect(picked()!.toRef(), {'materialId': 'c'});

    final (_, picked2) = await _open(t);
    await t.tap(find.byKey(const Key('load-more')));
    await t.pumpAndSettle();
    await t.tap(find.text('Gạch bán theo hộp'));
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(find.byKey(const Key('material-choose'))).onPressed, isNull);
    expect(picked2(), isNull);
  });

  test('vật liệu thợ nhập gửi contractorMaterialId (giá do server lấy)', () {
    expect(_m('x', 'X', custom: true).toRef(), {'contractorMaterialId': 'x'});
  });
}
