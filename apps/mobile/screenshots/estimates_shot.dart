import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/estimates/data/estimates_repository.dart';
import 'package:handoff_mobile/src/features/estimates/presentation/estimate_detail_screen.dart';
import 'package:handoff_mobile/src/features/estimates/presentation/estimates_tab.dart';

import '../test/helpers/samples.dart';
import 'shot.dart';

class _Repo implements EstimatesRepository {
  @override
  Future<Result<List<Json>>> list(String projectId) async =>
      Ok([sampleEstimate(), sampleEstimate(id: 'e2', name: 'Phương án cao cấp')]);
  @override
  noSuchMethod(Invocation i) => throw UnimplementedError();
}

void main() {
  testWidgets(
    'tab',
    (t) => shoot(
      t,
      '05-tab-du-toan',
      Scaffold(
        backgroundColor: const Color(0xFFF8F8F8),
        body: SafeArea(
          child: EstimatesTab(
            projectId: 'p1',
            location: 'Cầu Giấy, Hà Nội',
            repo: _Repo(),
            onCreateQuote: (_, _) async {},
          ),
        ),
      ),
    ),
  );
  testWidgets(
    'hang-muc',
    (t) => shoot(
      t,
      '06-hang-muc-du-toan',
      EstimateDetailScreen(estimate: sampleEstimate(), location: 'Cầu Giấy, Hà Nội', onConvertToQuote: (_, _) async {}),
      before: (t) async {
        await t.tap(find.byKey(const Key('category-0')));
        await t.tap(find.byKey(const Key('category-1')));
      },
    ),
  );
}
