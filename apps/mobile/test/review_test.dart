import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/acceptance/review_section.dart';

class _FakeRepo implements ReviewRepository {
  Json? review;
  final saved = <Json>[];
  @override
  Future<Result<Json?>> get(String projectId) async => Ok(review);
  @override
  Future<Result<Json>> save(String projectId, Json body) async {
    saved.add(body);
    review = {...body, 'id': 'r1'};
    return Ok(review!);
  }

  @override
  Future<Result<Json>> reply(String projectId, String text) async => Ok({...?review, 'reply': text});
}

Future<void> _pump(WidgetTester t, _FakeRepo repo, {required bool contractor}) async {
  await t.binding.setSurfaceSize(const Size(800, 1200));
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ReviewSection(
            key: UniqueKey(),
            projectId: 'p1',
            isContractor: contractor,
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
  testWidgets('khách: chưa có → chọn sao (bắt buộc chung) + nhận xét → lưu → hiện sao', (t) async {
    final repo = _FakeRepo();
    await _pump(t, repo, contractor: false);
    await t.tap(find.byKey(const Key('review-create')));
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(find.byKey(const Key('review-save'))).onPressed, isNull);
    await t.tap(find.byKey(const Key('rating-4')));
    await t.tap(find.byKey(const Key('quality-5')));
    await t.enterText(find.byType(TextField), 'Làm kỹ');
    await t.pump();
    await t.tap(find.byKey(const Key('review-save')));
    await t.pumpAndSettle();
    expect(repo.saved.single, {'rating': 4, 'quality': 5, 'comment': 'Làm kỹ'});
    expect(find.text('"Làm kỹ"'), findsOneWidget);
    expect(find.byKey(const Key('review-edit')), findsOneWidget);
  });

  testWidgets('thợ: chưa đánh giá → thông báo; có đánh giá chưa trả lời → nút Trả lời', (t) async {
    await _pump(t, _FakeRepo(), contractor: true);
    expect(find.text('Khách chưa đánh giá.'), findsOneWidget);
    await _pump(t, _FakeRepo()..review = {'id': 'r1', 'rating': 5}, contractor: true);
    expect(find.byKey(const Key('review-reply')), findsOneWidget);
  });
}
