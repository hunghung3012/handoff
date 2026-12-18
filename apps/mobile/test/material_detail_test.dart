import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/catalog/data/catalog_repository.dart';
import 'package:handoff_mobile/src/features/catalog/domain/material.dart';
import 'package:handoff_mobile/src/features/catalog/presentation/material_detail_screen.dart';

class _DetailRepo implements CatalogRepository {
  _DetailRepo(this.data);
  final MaterialDetail data;

  @override
  Future<Result<MaterialDetail>> materialDetail(String id) async => Ok(data);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const material = MaterialItem(id: 'm', categoryId: 'c', name: 'Gạch', unit: 'm2',
    custom: true, selectable: true, verified: false, sourceLabel: 'Giá thợ nhập');
  const history = [
    PriceEntry(unitPriceVnd: 120, priceSource: 'manual', via: 'manual', createdAt: '2026-12-18'),
    PriceEntry(unitPriceVnd: 100, priceSource: 'document', via: 'template', createdAt: '2026-12-17'),
    PriceEntry(unitPriceVnd: 125, priceSource: 'catalog', via: 'catalog', createdAt: '2026-12-16'),
  ];

  testWidgets('C6 [1]: màn rộng hai cột, điện thoại một cột và chỉ hiện thuộc tính có giá trị', (t) async {
    const item = MaterialItem(
      id: 'm', categoryId: 'c', category: 'Gạch lát nền', name: 'Gạch', unit: 'm2',
      custom: true, selectable: true, verified: false, sourceLabel: 'Giá thợ nhập',
      unitPrice: 194000, brand: 'Viglacera', code: '', quotedAt: '2000-01-02',
    );
    await t.binding.setSurfaceSize(const Size(1400, 900));
    await t.pumpWidget(MaterialApp(home: MaterialDetailScreen(
      id: 'm', repo: _DetailRepo(const MaterialDetail(material: item, priceHistory: history, usedIn: [])),
    )));
    await t.pumpAndSettle();
    expect(find.text('Thêm ảnh'), findsOneWidget);
    expect(find.text('Giá cũ > 90 ngày'), findsOneWidget);
    expect(find.text('Mã SP'), findsNothing);
    expect(find.text('Màu'), findsNothing);
    expect(t.getCenter(find.text('Hãng')).dy, t.getCenter(find.text('Viglacera').last).dy);
    final info = t.getRect(find.ancestor(of: find.text('Thông tin'), matching: find.byType(Card)));
    final prices = t.getRect(find.ancestor(of: find.text('Lịch sử giá'), matching: find.byType(Card)));
    expect(prices.left, greaterThan(info.right));

    await t.binding.setSurfaceSize(const Size(400, 850));
    await t.pumpAndSettle();
    final narrowInfo = t.getRect(find.ancestor(of: find.text('Thông tin'), matching: find.byType(Card)));
    final narrowPrices = t.getRect(find.ancestor(of: find.text('Lịch sử giá'), matching: find.byType(Card)));
    expect(narrowPrices.left, narrowInfo.left);
    expect(narrowPrices.top, greaterThanOrEqualTo(narrowInfo.bottom));
  });

  testWidgets('C6 [1]: có ảnh thì mở được ảnh lớn', (t) async {
    const url = 'https://example.test/material.png';
    await t.runAsync(() async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawColor(Colors.blue, BlendMode.src);
      final picture = recorder.endRecording();
      final info = ImageInfo(image: await picture.toImage(1, 1));
      picture.dispose();
      PaintingBinding.instance.imageCache.putIfAbsent(
        const NetworkImage(url), () => OneFrameImageStreamCompleter(Future.value(info)),
      );
    });
    const item = MaterialItem(
      id: 'm', categoryId: 'c', name: 'Gạch', unit: 'm2', custom: true,
      selectable: true, verified: false, sourceLabel: 'Giá thợ nhập', photoUrl: url,
    );
    await t.pumpWidget(MaterialApp(home: MaterialDetailScreen(
      id: 'm', repo: _DetailRepo(const MaterialDetail(material: item, priceHistory: [], usedIn: [])),
    )));
    await t.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('Thêm ảnh'), findsNothing);
    await t.tap(find.byType(Image));
    await t.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await t.tap(find.widgetWithIcon(IconButton, Icons.close));
    await t.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsNothing);
  });

  testWidgets('C6 [4]: lịch sử mới trước, phần trăm và chưa dùng', (t) async {
    await t.pumpWidget(MaterialApp(home: MaterialDetailScreen(id: 'm',
      repo: _DetailRepo(const MaterialDetail(material: material, priceHistory: history, usedIn: [])))));
    await t.pumpAndSettle();
    expect(find.text('+20%'), findsOneWidget);
    expect(find.text('−20%'), findsOneWidget);
    expect(find.text('Chưa dùng'), findsOneWidget);
    expect(t.getTopLeft(find.text('+20%')).dy, lessThan(t.getTopLeft(find.text('−20%')).dy));
  });

  testWidgets('C6 [4]: một mốc và dự toán đang dùng', (t) async {
    await t.pumpWidget(MaterialApp(home: MaterialDetailScreen(id: 'm',
      repo: _DetailRepo(MaterialDetail(material: material, priceHistory: [history[0]], usedIn: const [
        MaterialUsage(projectId: 'p', projectName: 'Nhà A', estimateId: 'e', estimateName: 'Dự toán A', createdAt: '2026-12-18'),
      ])))));
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.trending_up), findsNothing);
    expect(find.byIcon(Icons.trending_down), findsNothing);
    expect(find.text('Nhà A'), findsOneWidget);
    expect(find.text('Dự toán A'), findsOneWidget);
  });
}
