import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart' show CupertinoDialogAction;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/change_orders/change_order_page.dart';
import 'package:handoff_mobile/src/features/change_orders/change_orders_tab.dart';
import 'package:handoff_mobile/src/features/estimates/data/estimates_repository.dart' show Json;

import 'helpers/fake_api.dart';
import 'helpers/samples.dart';
import 'helpers/ui.dart';

Object? _posted;

/// G4 [5]: giữ repository thật khi ghi nháp và Xuất, thay ảnh QR tải qua mạng.
class _QrRepo extends ChangeOrdersRepository {
  _QrRepo(super.api);

  @override
  Future<Result<Uint8List>> qrSvg(String requestId) async {
    expect(requestId, 'req1');
    return Ok(
      utf8.encode('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 2 2"><rect width="1" height="1"/></svg>'),
    );
  }
}


/// G4 [7]: thẻ thanh toán: QR theo mọi yêu cầu, luồng SSE mở mãi (không tự kết nối lại trong test).
class _PayRepo extends ChangeOrdersRepository {
  _PayRepo(super.api);
  final events = StreamController<Json>.broadcast();

  @override
  Future<Result<Uint8List>> qrSvg(String requestId) async =>
      Ok(utf8.encode('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 2 2"><rect width="1" height="1"/></svg>'));

  @override
  Stream<Json> paymentEvents(String projectId) => events.stream;
}

Json _manual(String id, int seq, Json payment) => {
  'id': id,
  'seq': seq,
  'kind': 'manual',
  'status': 'approved',
  'title': 'Phát sinh $seq',
  'reason': 'Nội dung $seq',
  'deltaVnd': payment['amountVnd'],
  'exportedAt': '2026-12-22T05:00:00.000Z',
  'transferRequestId': payment['requestId'],
  'payment': payment,
};

Json _payment(String id, String status, int amount, int received, List<Json> txs) => {
  'requestId': id,
  'code': 'HD$id',
  'status': status,
  'amountVnd': amount,
  'receivedVnd': received,
  'remainingVnd': amount > received ? amount - received : 0,
  'overVnd': received > amount ? received - amount : 0,
  'qrAmountVnd': amount > received ? amount - received : amount,
  'bank': {'bin': '970422', 'accountNo': '0123456789', 'accountName': 'NGUYEN VAN THO', 'bankName': 'MB Bank'},
  if (status == 'paid') 'paidAt': '2026-12-22T05:30:00.000Z',
  'transactions': txs,
};

Json _tx(String id, int amount) => {
  'transactionAt': '2026-12-22T05:10:00.000Z',
  'gateway': 'MBBank',
  'referenceCode': 'FT$id',
  'providerTxId': id,
  'content': 'HD chuyen tien',
  'amountVnd': amount,
};

Routes _paymentRoutes() => {
  '/v1/projects/p1/change-orders': (_) => {
    'items': [
      _manual('co3', 3, _payment('REQA', 'partial', 2000000, 1000000, [_tx('t1', 1000000)])),
      _manual('co4', 4, _payment('REQB', 'paid', 1500000, 1500000, [_tx('t2', 1000000), _tx('t3', 500000)])),
    ],
  },
};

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
  test('G4 [5]: SSE tách đúng gói UTF-8, bỏ ready và ping, báo lỗi JSON hỏng', () async {
    final bytes = utf8.encode(
      'retry: 3000\n\nevent: ready\ndata: {}\n\n: ping\n\n'
      'event: transfer\ndata: {"type":"transaction","txId":"mã"}\n\n'
      'event: transfer\r\ndata: {"type":"request","status":"paid"}\r\n\r\n',
    );
    final chunks = Stream.fromIterable(bytes.map((b) => [b]));
    expect(await decodePaymentEvents(chunks).toList(), [
      {'type': 'transaction', 'txId': 'mã'},
      {'type': 'request', 'status': 'paid'},
    ]);
    final invalid = Stream.value(utf8.encode('event: transfer\ndata: {\n\n'));
    await expectLater(decodePaymentEvents(invalid).toList(), throwsFormatException);
  });

  testWidgets('G4 [5]: nhập số tiền → kiểm tra nháp → sửa → xác nhận Xuất và mở QR', (t) async {
    await t.binding.setSurfaceSize(const Size(393, 852));
    addTearDown(() => t.binding.setSurfaceSize(null));
    Map<String, dynamic>? order;
    Map<String, dynamic> save(Object? data) {
      final body = data as Map<String, dynamic>;
      return order = {...body, 'id': 'co2', 'seq': 2, 'status': 'draft', 'deltaVnd': body['amountVnd']};
    }

    final api = await bootWithFakeApi({
      '/v1/projects/p1/change-orders': (_) => {
        'items': [?order],
      },
      'POST /v1/projects/p1/change-orders': save,
      'PUT /v1/change-orders/co2': save,
      'POST /v1/change-orders/co2/export': (_) =>
          order = {...order!, 'status': 'approved', 'transferRequestId': 'req1'},
    }, signIn: false);
    await t.pumpWidget(
      uiApp(
        Scaffold(
          body: ChangeOrdersTab(projectId: 'p1', isContractor: true, canCreate: true, repo: _QrRepo(api)),
        ),
      ),
    );
    Future<void> tap(String key) async {
      await t.tap(find.byKey(Key(key)));
      await t.pumpAndSettle();
    }

    await t.pumpAndSettle();
    await tap('new-change-order');
    expect(find.text('Theo hạng mục'), findsOneWidget);
    await tap('co-new-manual');
    await tap('co-manual-save');
    expect(find.text('Phát sinh phải có nội dung'), findsOneWidget);
    expect(api.writes, isEmpty);
    await t.enterText(find.byKey(const Key('co-manual-reason')), ' Vận chuyển ');
    await t.enterText(find.byKey(const Key('co-manual-amount')), '1500000');
    await t.pumpAndSettle();
    final amount = find.descendant(of: find.byKey(const Key('co-manual-amount')), matching: find.byType(TextField));
    expect(t.widget<TextField>(amount).controller!.text, '1.500.000');
    await tap('co-manual-save');
    expect(order, containsPair('kind', 'manual'));
    expect(order, containsPair('amountVnd', 1500000));
    expect(order, containsPair('reason', 'Vận chuyển'));
    expect(find.text('Gửi khách'), findsNothing);
    await tap('co-edit-co2');
    expect(t.widget<TextField>(amount).controller!.text, '1.500.000');
    await t.enterText(find.byKey(const Key('co-manual-title')), 'Giao hàng');
    await tap('co-manual-save');
    expect(find.text('Giao hàng'), findsOneWidget);
    await tap('co-export-co2');
    expect(find.textContaining('Khoản 1.500.000 đ'), findsOneWidget);
    expect(api.writes, ['POST /v1/projects/p1/change-orders', 'PUT /v1/change-orders/co2']);
    await t.tap(find.widgetWithText(CupertinoDialogAction, 'Xuất & tạo QR'));
    await t.pumpAndSettle();
    expect(api.writes.last, 'POST /v1/change-orders/co2/export');
    expect(find.text('Mã QR chuyển khoản'), findsOneWidget);
    expect(find.byType(SvgPicture), findsOneWidget);
  });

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
    await t.tap(find.widgetWithText(CupertinoDialogAction, 'Duyệt phát sinh'));
    await t.pumpAndSettle();
    expect(api.writes, ['POST /v1/change-orders/co1/approve']);
  });

  testWidgets('G4 [7]: thẻ thanh toán: trả một phần (còn thiếu, QR bù), đã trả (xanh, biên nhận, lịch sử), khách không có nút thợ', (t) async {
    await t.binding.setSurfaceSize(const Size(900, 2600));
    addTearDown(() => t.binding.setSurfaceSize(null));
    for (final contractor in [true, false]) {
      final api = await bootWithFakeApi(_paymentRoutes(), signIn: false);
      final repo = _PayRepo(api);
      await t.pumpWidget(uiApp(Scaffold(
        body: ChangeOrdersTab(projectId: 'p1', isContractor: contractor, canCreate: contractor, repo: repo),
      )));
      await t.pumpAndSettle();
      expect(find.text('Trả một phần'), findsOneWidget);
      expect(find.text('Còn thiếu 1.000.000 đ'), findsOneWidget);
      expect(find.text('QR đã đổi sang phần còn thiếu'), findsOneWidget);
      expect(find.byKey(const Key('co-copy-code-REQA')), findsOneWidget);
      expect(find.byType(SvgPicture), findsOneWidget); // chỉ khoản chưa đủ mới có QR
      expect(find.text('Đã thanh toán'), findsOneWidget);
      expect(find.textContaining('Đã thanh toán lúc 12:30 22/12/2026'), findsOneWidget);
      expect(find.byKey(const Key('co-receipt-REQB')), findsOneWidget);
      for (final id in ['t1', 't2', 't3']) {
        expect(find.byKey(Key('co-transaction-$id')), findsOneWidget);
      }
      expect(find.textContaining('Xuất'), findsNothing);
      expect(find.byKey(const Key('new-change-order')), contractor ? findsOneWidget : findsNothing);
      await repo.events.close();
    }
  });
}
