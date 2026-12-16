import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/estimates/data/estimates_repository.dart';
import 'package:handoff_mobile/src/features/estimates/presentation/estimate_detail_screen.dart';
import 'package:handoff_mobile/src/features/estimates/presentation/estimates_tab.dart';

import 'helpers/samples.dart';
import 'helpers/ui.dart';

class _Repo implements EstimatesRepository {
  _Repo(this.items);
  final List<Json> items;
  @override
  Future<Result<List<Json>>> list(String projectId) async => Ok(items);
  @override
  noSuchMethod(Invocation i) => throw UnimplementedError('${i.memberName}');
}

void main() {
  setUp(() {});

  testWidgets('tab Dự toán: thẻ kiểu app cũ, nút Chuyển thành báo giá gọi với mức trung vị', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1200));
    final calls = <(String, String)>[];
    await t.pumpWidget(
      uiApp(
        Scaffold(
          body: EstimatesTab(
            projectId: 'p1',
            location: 'Cầu Giấy',
            repo: _Repo([sampleEstimate(), sampleEstimate(id: 'e2', name: null)]),
            onCreateQuote: (e, tier) async => calls.add((e['id'] as String, tier)),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Dự án sơn phòng ngủ'), findsOneWidget);
    expect(find.text('Dự toán 30/10/2026'), findsOneWidget, reason: 'chưa đặt tên thì gọi theo ngày');
    expect(find.text('VND 25,404,192'), findsNWidgets(2));
    expect(find.text('2 hạng mục · Phòng ngủ'), findsNWidgets(2));
    expect(find.byKey(const Key('new-estimate')), findsOneWidget);
    expect(find.byKey(const Key('open-assistant')), findsOneWidget);

    await t.tap(find.byKey(const Key('convert-e1')));
    await t.pumpAndSettle();
    expect(calls, [('e1', 'median')]);

    // So sánh: bật chế độ chọn, chọn 2 → nút So sánh (2).
    await t.tap(find.byKey(const Key('compare-toggle')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('cmp-e1')));
    await t.tap(find.byKey(const Key('cmp-e2')));
    await t.pumpAndSettle();
    expect(find.text('So sánh (2)'), findsOneWidget);
  });

  testWidgets('sau khi ký: không lập dự toán mới, không chuyển thành báo giá', (t) async {
    await t.pumpWidget(
      uiApp(
        Scaffold(
          body: EstimatesTab(
            projectId: 'p1',
            canEdit: false,
            repo: _Repo([sampleEstimate()]),
            onCreateQuote: (_, _) async {},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byKey(const Key('new-estimate')), findsNothing);
    expect(find.byKey(const Key('convert-e1')), findsNothing);
  });

  testWidgets('màn hạng mục: nhóm mở/gập, dòng "SL x đơn giá", chân trang theo mức giá, Chuyển thành → Báo giá', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(500, 1000));
    String? tier;
    await t.pumpWidget(
      uiApp(
        EstimateDetailScreen(
          estimate: sampleEstimate(),
          location: 'Cầu Giấy',
          onConvertToQuote: (e, tr) async => tier = tr,
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Phòng ngủ · Tường · Sơn tường 2 lớp'), findsOneWidget);
    expect(find.text('VND 5,040,000'), findsOneWidget);
    expect(find.text('Sơn nội thất cao cấp (thùng 18 lít)'), findsNothing, reason: 'nhóm đang gập');
    await t.tap(find.byKey(const Key('category-0')));
    await t.pumpAndSettle();
    expect(find.text('Sơn nội thất cao cấp (thùng 18 lít)'), findsOneWidget);
    expect(find.text('12.00 lít x VND 270,000'), findsOneWidget);
    expect(find.text('Nhân công'), findsOneWidget);
    expect(find.text('Chi phí chung (10%) :'), findsOneWidget);
    expect(find.text('VND 25,404,192'), findsOneWidget);

    await t.tap(find.byKey(const Key('tier-max')));
    await t.pumpAndSettle();
    expect(find.text('VND 30,485,030'), findsOneWidget);

    await t.tap(find.byKey(const Key('convert-to')));
    await t.pumpAndSettle();
    await t.tap(find.text('Báo giá (mức cao)'));
    await t.pumpAndSettle();
    expect(tier, 'max');
  });
}
