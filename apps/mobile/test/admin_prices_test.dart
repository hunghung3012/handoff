import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/admin/admin_prices_screen.dart';

class _FakeRepo implements AdminRepository {
  final calls = <(Map<String, String>, int, bool)>[];
  @override
  Future<Result<bool>> isAdmin() async => const Ok(true);
  @override
  Future<Result<List<Json>>> priceTables() async => const Ok([
    {'id': 'ha-noi-2026q3', 'asOf': '2026-10-15', 'published': 9, 'provisional': 7, 'note': 'Sở XD'},
  ]);
  @override
  Future<Result<Json>> importPrices({
    required Map<String, String> fields,
    required List<(Uint8List, String)> pdfs,
    required bool apply,
    void Function(double)? onProgress,
  }) async {
    calls.add((fields, pdfs.length, apply));
    return Ok({
      'tableId': 'ha-noi-2026q4',
      'applied': apply,
      'documents': [
        {'title': 'pl1', 'rows': 120, 'priced': 110},
      ],
      'prices': [
        {'resourceId': 'tile_floor', 'min': 172000, 'median': 220000, 'max': 268000, 'kept': 3, 'dropped': 0},
      ],
      'unmatchedRules': ['paint'],
      'provisional': <String>[],
      'missingResources': <String>[],
    });
  }
}

void main() {
  testWidgets('chọn PDF → xem trước (chưa ghi) → mới bật Nạp; đổi thông tin thì phải xem trước lại', (t) async {
    final repo = _FakeRepo();
    await t.binding.setSurfaceSize(const Size(900, 1600));
    await t.pumpWidget(
      MaterialApp(
        home: AdminPricesScreen(
          repo: repo,
          tasks: BackgroundTasks(),
          pickPdfs: () async => [
            (Uint8List.fromList([0x25, 0x50, 0x44, 0x46]), 'pl1.pdf'),
          ],
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('ha-noi-2026q3'), findsOneWidget);
    FilledButton btn(String k) => t.widget<FilledButton>(find.byKey(Key(k)));
    expect(btn('admin-apply').onPressed, isNull);

    await t.enterText(find.byKey(const Key('admin-period')), '2026Q4');
    await t.enterText(find.byKey(const Key('admin-asOf')), '2026-12-31');
    await t.tap(find.byKey(const Key('admin-pick')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('admin-preview')));
    await t.pumpAndSettle();
    expect(repo.calls.single.$3, isFalse);
    expect(repo.calls.single.$1, containsPair('period', '2026Q4'));
    expect(repo.calls.single.$1['titles'], '["pl1"]');
    expect(find.byKey(const Key('admin-summary')), findsOneWidget);
    expect(find.textContaining('tile_floor: 172.000'), findsOneWidget);
    expect(btn('admin-apply').onPressed, isNotNull);

    // Sửa kỳ → kết quả xem trước không còn đúng → tắt Nạp.
    await t.enterText(find.byKey(const Key('admin-period')), '2027Q1');
    await t.pump();
    expect(btn('admin-apply').onPressed, isNull);
    await t.tap(find.byKey(const Key('admin-preview')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('admin-apply')));
    await t.pumpAndSettle();
    expect(repo.calls.last.$3, isTrue);
    expect(find.byKey(const Key('admin-summary')), findsNothing);
  });
}
