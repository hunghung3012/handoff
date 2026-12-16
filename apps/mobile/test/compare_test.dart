import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/estimates/data/estimates_repository.dart';
import 'package:handoff_mobile/src/features/estimates/presentation/compare_screen.dart';

class _FakeRepo implements EstimatesRepository {
  final tiers = <String>[];
  @override
  Future<Result<Json>> compare(String projectId, List<String> ids, {String tier = 'median'}) async {
    tiers.add(tier);
    return Ok({
      'tier': tier,
      'options': [
        {'id': 'a', 'name': 'Cơ bản', 'stalePrices': false},
        {'id': 'b', 'name': 'Cao cấp', 'stalePrices': true},
      ],
      'rows': [
        {
          'key': 'k1',
          'label': 'Phòng ngủ · Lát sàn',
          'amountsVnd': [6000000, 9000000],
          'diffsVnd': [0, 3000000],
          'details': ['Gạch 60x60', 'Granite'],
        },
        {
          'key': 'k2',
          'label': 'Phòng ngủ · Sơn trần',
          'amountsVnd': [1000000, null],
          'diffsVnd': [0, null],
          'details': [null, null],
        },
      ],
      'totalsVnd': [10000000, 13333333],
      'totalDiffsVnd': [0, 3333333],
      'totalDiffPcts': ['0.0', '33.3'],
      'cheapest': 0,
    });
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  testWidgets('bảng so sánh: số từng phương án, chênh so với gốc, rẻ nhất; đổi mức giá gọi lại', (t) async {
    final repo = _FakeRepo();
    await t.binding.setSurfaceSize(const Size(1000, 1200));
    await t.pumpWidget(
      MaterialApp(
        home: CompareScreen(projectId: 'p1', estimateIds: const ['a', 'b'], repo: repo, tasks: BackgroundTasks()),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Cơ bản'), findsOneWidget);
    expect(find.text('Granite'), findsOneWidget);
    expect(find.text('+${vnd(3000000)}'), findsOneWidget);
    expect(find.text('—'), findsOneWidget); // phương án 2 không có sơn trần
    expect(find.text('33.3%'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('total-0')), matching: find.text('Rẻ nhất')), findsOneWidget);
    expect(find.text('giá cũ'), findsOneWidget);

    await t.tap(find.text('Giá cao'));
    await t.pumpAndSettle();
    expect(repo.tiers, ['median', 'max']);
  });
}
