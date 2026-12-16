import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/quotes/data/quotes_repository.dart';
import 'package:handoff_mobile/src/features/quotes/presentation/quote_detail_screen.dart';
import 'package:handoff_mobile/src/features/quotes/presentation/quotes_screen.dart';

import 'helpers/samples.dart';
import 'helpers/ui.dart';

class _Repo implements QuotesRepository {
  _Repo(this.q);
  Json q;
  final calls = <String>[];
  Json? lastTerms;
  String? lastTier;

  @override
  Future<Result<Json>> update(String id, {String? priceTier, Json? terms}) async {
    calls.add('update');
    lastTerms = terms;
    lastTier = priceTier;
    q = {
      ...q,
      'priceTier': priceTier,
      'terms': {...q['terms'] as Json, ...?terms},
    };
    return Ok(q);
  }

  @override
  Future<Result<Json>> send(String id) async {
    calls.add('send');
    return Ok(q = {...q, 'status': 'sent', 'sentAt': '2026-12-02T08:00:00Z'});
  }

  @override
  Future<Result<Json>> respond(String id, String action, {String? note}) async {
    calls.add(action);
    return Ok(q = {...q, 'status': action == 'approve' ? 'approved' : 'rejected'});
  }

  @override
  Future<Result<List<Json>>> listAll() async => Ok([
    q,
    sampleQuote(id: 'q2', status: 'approved', terms: {'title': 'Lát sàn bếp'}),
  ]);

  @override
  noSuchMethod(Invocation i) => throw UnimplementedError('${i.memberName}');
}

void main() {
  testWidgets('thợ: sửa nháp (tên, lời giới thiệu, mức giá) → Lưu → Gửi khách; tab Khách xem', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1400));
    final repo = _Repo(sampleQuote());
    await t.pumpWidget(uiApp(QuoteDetailScreen(quote: repo.q, isContractor: true, repo: repo)));
    await t.pumpAndSettle();
    expect(find.text('Báo giá v1'), findsOneWidget);
    expect(find.text('Phạm vi công việc'), findsOneWidget);
    expect(find.text('36.00 m2'), findsOneWidget);

    await t.enterText(find.byKey(const Key('quote-title')).first, 'Sơn lại phòng ngủ');
    await t.enterText(find.byKey(const Key('quote-intro')).first, 'Kính gửi anh Nam');
    await t.ensureVisible(find.byKey(const Key('quote-tier-max')));
    await t.tap(find.byKey(const Key('quote-tier-max')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('quote-save')));
    await t.pumpAndSettle();
    expect(repo.calls, ['update']);
    expect(repo.lastTier, 'max');
    expect(repo.lastTerms, containsPair('title', 'Sơn lại phòng ngủ'));
    expect(repo.lastTerms, containsPair('intro', 'Kính gửi anh Nam'));

    await t.tap(find.byKey(const Key('tab-preview')));
    await t.pumpAndSettle();
    expect(find.text('BÁO GIÁ'), findsOneWidget);
    expect(find.text('Kính gửi anh Nam'), findsOneWidget);
    expect(find.text('Đặt cọc (khi ký hợp đồng)'), findsOneWidget);

    await t.pump(const Duration(seconds: 5)); // chờ SnackBar "Đã lưu nháp" tắt
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('quote-send')));
    await t.pumpAndSettle();
    await t.tap(find.text('Gửi'));
    await t.pumpAndSettle();
    expect(repo.calls, ['update', 'send']);
    expect(find.byKey(const Key('quote-send')), findsNothing, reason: 'đã gửi thì không sửa / gửi lại');
  });

  testWidgets('khách: chỉ xem bản trình bày, Duyệt báo giá', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1400));
    final repo = _Repo(sampleQuote(status: 'sent', terms: {'title': 'Sơn lại phòng ngủ'}));
    await t.pumpWidget(uiApp(QuoteDetailScreen(quote: repo.q, isContractor: false, repo: repo)));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('tab-edit')), findsNothing);
    expect(find.text('BÁO GIÁ'), findsOneWidget);
    await t.tap(find.byKey(const Key('quote-approve')));
    await t.pumpAndSettle();
    await t.tap(find.text('Gửi'));
    await t.pumpAndSettle();
    expect(repo.calls, ['approve']);
  });

  testWidgets('tab Báo giá toàn cục: thẻ kèm tên dự án, lọc theo trạng thái, đã duyệt có Tạo phát sinh', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1400));
    final repo = _Repo(sampleQuote(terms: {'intro': 'Lời nhắn'}));
    await t.pumpWidget(uiApp(QuotesScreen(isContractor: true, repo: repo)));
    await t.pumpAndSettle();
    expect(find.text('Báo giá v1'), findsOneWidget);
    expect(find.text('Lát sàn bếp'), findsOneWidget);
    expect(find.text('Sơn phòng ngủ nhà anh Nam'), findsNWidgets(2));
    expect(find.byKey(const Key('create-co-q2')), findsOneWidget);
    await t.ensureVisible(find.byKey(const Key('quote-chip-approved')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('quote-chip-approved')));
    await t.pumpAndSettle();
    expect(find.text('Báo giá v1'), findsNothing);
    expect(find.text('Lát sàn bếp'), findsOneWidget);
  });
}
