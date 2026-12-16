import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/features/change_orders/change_order_page.dart';
import 'package:handoff_mobile/src/features/change_orders/change_orders_tab.dart';

import 'helpers/fake_api.dart';
import 'helpers/samples.dart';
import 'helpers/ui.dart';

Object? _posted;

Routes _routes() => {
  '/v1/projects/p1/rooms': (_) => {
    'items': [
      {'id': 'r1', 'name': 'Phòng ngủ', 'kind': 'bedroom'},
    ],
  },
  '/v1/projects/p1/catalog/works': (_) => {
    'items': [
      {'surface': 'wall', 'work': 'paint', 'normName': 'Sơn tường', 'unit': 'm2', 'materials': <Object>[]},
    ],
  },
  '/v1/quotes/q1': (_) => sampleQuote(status: 'approved'),
  'POST /v1/projects/p1/change-orders': (b) {
    _posted = b;
    return {'id': 'co1'};
  },
  '/v1/projects/p1/change-orders': (_) => {
    'items': [
      {
        'id': 'co1',
        'seq': 1,
        'status': 'sent',
        'reason': 'Khách muốn sơn thêm ban công',
        'deltaVnd': 1454440,
        'lines': [
          {'changeType': 'add', 'room': 'Ban công', 'surface': 'wall', 'work': 'paint', 'quantity': '8.00'},
        ],
      },
    ],
  },
  'POST /v1/change-orders/co1/approve': (_) => {'id': 'co1', 'status': 'approved'},
};

void main() {
  testWidgets('trang lập phát sinh: thêm dòng + lấy dòng từ báo giá đã ký (mặc định Bớt) → Lưu nháp', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1300));
    await bootWithFakeApi(_routes(), signIn: false);
    bool? saved;
    await t.pumpWidget(
      uiApp(
        Builder(
          builder: (ctx) => TextButton(
            onPressed: () async => saved = await Navigator.of(ctx).push<bool>(
              MaterialPageRoute(
                builder: (_) => const ChangeOrderPage(projectId: 'p1', signedQuoteId: 'q1'),
              ),
            ),
            child: const Text('mở'),
          ),
        ),
      ),
    );
    await t.tap(find.text('mở'));
    await t.pumpAndSettle();

    await t.enterText(find.byKey(const Key('co-reason')).first, 'Khách đổi ý');
    await t.tap(find.byKey(const Key('co-add-line')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('line-qty')).first, '8');
    await t.ensureVisible(find.byKey(const Key('line-ok')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('line-ok')));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('co-from-quote')));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const Key('quote-line-1')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('quote-line-1')));
    await t.pumpAndSettle();
    expect(find.text('Thêm'), findsWidgets);
    expect(find.text('Bớt'), findsOneWidget);

    await t.tap(find.byKey(const Key('co-save')));
    await t.pumpAndSettle();
    expect(saved, isTrue);
    final body = _posted! as Map;
    expect(body['reason'], 'Khách đổi ý');
    expect(body['lines'], [
      {'changeType': 'add', 'surface': 'wall', 'work': 'paint', 'quantity': '8'},
      {
        'changeType': 'remove',
        'roomId': 'r1',
        'surface': 'ceiling',
        'work': '${sampleQuote()['lines'][1]['work']}',
        'quantity': '12.00',
      },
    ]);
  });

  testWidgets('tab Phát sinh (khách): thẻ kiểu app cũ, Duyệt phải xác nhận', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1300));
    final api = await bootWithFakeApi(_routes(), signIn: false);
    await t.pumpWidget(uiApp(const Scaffold(body: ChangeOrdersTab(projectId: 'p1', isContractor: false))));
    await t.pumpAndSettle();
    expect(find.text('Phát sinh #1'), findsOneWidget);
    expect(find.text('Chờ khách duyệt'), findsOneWidget);
    expect(find.text('+ VND 1,454,440'), findsOneWidget);
    await t.tap(find.byKey(const Key('co-approve-co1')));
    await t.pumpAndSettle();
    await t.tap(find.text('Duyệt phát sinh').last);
    await t.pumpAndSettle();
    expect(api.writes, ['POST /v1/change-orders/co1/approve']);
  });
}
