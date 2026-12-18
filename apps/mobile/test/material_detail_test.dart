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

  testWidgets('C6 [4]: lịch sử mới trước, phần trăm và chưa dùng', (t) async {
    await t.pumpWidget(MaterialApp(home: MaterialDetailScreen(id: 'm',
      repo: _DetailRepo(const MaterialDetail(material: material, priceHistory: history, usedIn: [])))));
    await t.pumpAndSettle();
    expect(find.text('▲ 20%'), findsOneWidget);
    expect(find.text('▼ 20%'), findsOneWidget);
    expect(find.text('Chưa dùng'), findsOneWidget);
    expect(t.getTopLeft(find.text('▲ 20%')).dy, lessThan(t.getTopLeft(find.text('▼ 20%')).dy));
  });

  testWidgets('C6 [4]: một mốc và dự toán đang dùng', (t) async {
    await t.pumpWidget(MaterialApp(home: MaterialDetailScreen(id: 'm',
      repo: _DetailRepo(MaterialDetail(material: material, priceHistory: [history[0]], usedIn: const [
        MaterialUsage(projectId: 'p', projectName: 'Nhà A', estimateId: 'e', estimateName: 'Dự toán A', createdAt: '2026-12-18'),
      ])))));
    await t.pumpAndSettle();
    expect(find.textContaining('▲'), findsNothing);
    expect(find.textContaining('▼'), findsNothing);
    expect(find.text('Nhà A'), findsOneWidget);
    expect(find.text('Dự toán A'), findsOneWidget);
  });
}
