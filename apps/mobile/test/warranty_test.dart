import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/acceptance/warranty_section.dart';

class _FakeRepo implements WarrantyRepository {
  _FakeRepo(this.items);
  final List<Json> items;
  final acts = <(String, String, Json)>[];
  @override
  Future<Result<List<Json>>> list(String projectId) async => Ok(items);
  @override
  Future<Result<Json>> act(String id, String action, [Json body = const {}]) async {
    acts.add((id, action, body));
    return const Ok({});
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Json _claim(String status, {int seq = 1}) => {
  'id': 'c$seq',
  'seq': seq,
  'status': status,
  'note': 'Trần thấm',
  'reopenCount': 0,
  'rejectReason': status == 'rejected' ? 'Ngoài HĐ' : null,
};

Future<void> _pump(WidgetTester t, _FakeRepo repo, {required bool contractor, bool canCreate = true}) async {
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: WarrantySection(
            key: UniqueKey(),
            projectId: 'p1',
            isContractor: contractor,
            canCreate: canCreate,
            repo: repo,
            tasks: BackgroundTasks(),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets('khách: nút báo bảo hành; thợ báo đã xử lý → khách Đạt / Chưa đạt', (t) async {
    final repo = _FakeRepo([_claim('resolved'), _claim('rejected', seq: 2)]);
    await _pump(t, repo, contractor: false);
    expect(find.byKey(const Key('warranty-create')), findsOneWidget);
    expect(find.textContaining('lý do: Ngoài HĐ'), findsOneWidget);
    await t.tap(find.text('Chưa đạt'));
    await t.pumpAndSettle();
    expect(repo.acts.single.$2, 'reopen');
  });

  testWidgets('thợ: yêu cầu mới có Nhận / Từ chối, không có nút báo; hết bảo hành thì khách không báo được', (t) async {
    await _pump(t, _FakeRepo([_claim('open')]), contractor: true);
    expect(find.byKey(const Key('warranty-accept')), findsOneWidget);
    expect(find.text('Từ chối'), findsOneWidget);
    expect(find.byKey(const Key('warranty-create')), findsNothing);
    await _pump(t, _FakeRepo([]), contractor: false, canCreate: false);
    expect(find.byKey(const Key('warranty-create')), findsNothing);
    expect(find.text('Chưa có yêu cầu bảo hành.'), findsOneWidget);
  });
}
