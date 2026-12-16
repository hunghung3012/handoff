import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/quotes/data/quotes_repository.dart';
import 'package:handoff_mobile/src/features/quotes/presentation/quote_detail_screen.dart';
import 'package:handoff_mobile/src/features/quotes/presentation/quotes_screen.dart';

import '../test/helpers/samples.dart';
import 'shot.dart';

final _q = sampleQuote(
  terms: {
    'title': 'Sơn lại phòng ngủ',
    'intro': 'Kính gửi anh Nam, em gửi báo giá sơn lại phòng ngủ theo khảo sát ngày 30/10.',
    'startDate': '2027-01-05',
    'endDate': '2027-01-12',
  },
);

class _Repo implements QuotesRepository {
  @override
  Future<Result<List<Json>>> listAll() async => Ok([
    {..._q, 'status': 'sent'},
    sampleQuote(id: 'q2', status: 'approved', terms: {'title': 'Lát sàn bếp', 'intro': 'Gạch 60x60 vân đá'}),
    sampleQuote(id: 'q3', status: 'revision_requested', version: 2),
  ]);
  @override
  noSuchMethod(Invocation i) => throw UnimplementedError();
}

void main() {
  testWidgets('tab', (t) => shoot(t, '09-tab-bao-gia', QuotesScreen(isContractor: true, repo: _Repo())));
  testWidgets('sua', (t) => shoot(t, '10-bao-gia-sua', QuoteDetailScreen(quote: _q, isContractor: true)));
  testWidgets(
    'xem',
    (t) => shoot(t, '11-bao-gia-khach-xem', QuoteDetailScreen(quote: {..._q, 'status': 'sent'}, isContractor: false)),
  );
}
