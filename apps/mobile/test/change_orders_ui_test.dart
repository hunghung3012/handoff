import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/cupertino.dart' show CupertinoDialogAction;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart' show PhotoAttachField, UploadFile;
import 'package:handoff_mobile/src/core/di/injector.dart';
import 'package:handoff_mobile/src/core/maps/maps.dart';
import 'package:handoff_mobile/src/core/network/api_exception.dart';
import 'package:handoff_mobile/src/core/photos/project_photos_repository.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/change_orders/change_order_page.dart';
import 'package:handoff_mobile/src/features/change_orders/change_orders_tab.dart';
import 'package:handoff_mobile/src/features/estimates/data/estimates_repository.dart' show Json;

import 'helpers/cash_location.dart';
import 'helpers/fake_api.dart';
import 'helpers/samples.dart';
import 'helpers/ui.dart';

Object? _posted;

/// G4 [5]: giữ repository thật khi ghi nháp và Xuất, thay ảnh QR tải qua mạng.
class _QrRepo extends ChangeOrdersRepository {
  _QrRepo(super.api);

  @override
  Future<Result<Uint8List>> qrSvg(String requestId, {int? amount}) async {
    expect(requestId, 'req1');
    expect(amount, isNull);
    return Ok(
      utf8.encode('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 2 2"><rect width="1" height="1"/></svg>'),
    );
  }
}

/// G4 [7]: giữ repository thật để kiểm tra cả query QR và loại ảnh gửi gateway.
class _PaymentApi extends FakeApi {
  _PaymentApi(Routes routes) : super(getIt(), routes);
  final qrPaths = <String>[];
  bool failUpload = false;
  bool rejectCash = false;

  @override
  Future<Result<T>> post<T>(String path, Object? body, T Function(dynamic json) parse) async {
    if (rejectCash && path.endsWith('/cash')) {
      return Err(const ApiException('CONFLICT', 'Yêu cầu đã thanh toán đủ hoặc đã huỷ', status: 409));
    }
    return super.post(path, body, parse);
  }

  @override
  Future<Result<Uint8List>> getBytes(String path, {void Function(double)? onProgress}) async {
    qrPaths.add(path);
    return Ok(
      utf8.encode('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 2 2"><rect width="1" height="1"/></svg>'),
    );
  }

  @override
  Future<Result<T>> upload<T>(
    String path, {
    required Map<String, String> fields,
    required List<(List<int>, String)> files,
    required T Function(dynamic json) parse,
    void Function(double)? onProgress,
    CancelToken? cancelToken,
  }) async {
    expect(path, '/v1/projects/p1/photos');
    expect(fields['kind'], 'payment');
    if (failUpload) return Err(const ApiException('UPLOAD_FAILED', 'Lỗi tải ảnh'));
    return Ok(parse({
      'items': [
        {'id': 'proof1', 'thumbUrl': 'https://example.test/proof1.jpg'},
      ],
    }));
  }
}

/// G4 [7]: giữ kết nối SSE mở để kiểm tra việc tải lại chủ động sau khi nhận tiền mặt.
class _PayRepo extends ChangeOrdersRepository {
  _PayRepo(super.api);
  final events = StreamController<Json>.broadcast();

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

/// G4 [3]: mặc định từ chối quyền, mỗi test có thể cấp toạ độ ngay hoặc trả về muộn.
class _CashGps implements LocationService {
  _CashGps(this.locate);
  final Future<GeoPoint> Function()? locate;

  @override
  Future<GeoPoint> current() async => locate?.call() ?? (throw const LocationFailure('Chưa được cho phép lấy vị trí'));
}

/// G4 [7], [3]: mở thẻ phát sinh trên điện thoại với GPS và API giả.
Future<_PaymentApi> _openPayment(
  WidgetTester t,
  Routes routes, {
  bool contractor = true,
  Future<GeoPoint> Function()? locate,
}) async {
  await t.binding.setSurfaceSize(const Size(393, 852));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await bootWithFakeApi(routes, signIn: false);
  useOfflineMap();
  final api = _PaymentApi(routes);
  getIt
    ..unregister<LocationService>()
    ..registerSingleton<LocationService>(_CashGps(locate))
    ..unregister<ProjectPhotosRepository>()
    ..registerSingleton(ProjectPhotosRepository(api));
  final repo = _PayRepo(api);
  addTearDown(repo.events.close);
  await t.pumpWidget(uiApp(Scaffold(
    body: ChangeOrdersTab(projectId: 'p1', isContractor: contractor, repo: repo),
  )));
  await t.pumpAndSettle();
  return api;
}

Routes _routes() => {
  '/v1/projects/p1/rooms': (_) => {
    'items': [
      {'id': 'r1', 'name': 'Phòng ngủ', 'kind': 'bedroom'},
    ],
  },
  '/v1/projects/p1/catalog/work-items?common=true&offset=0&limit=30': (_) => {
    'total': 1, 'groups': [],
    'items': [
      {'code': 'AK.84112', 'label': 'Sơn tường', 'unit': 'm2', 'unitPrice': 10000,
       'surfaces': [{'surface': 'wall', 'work': 'paint'}]},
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
    await t.tap(find.text('Tường'));
    await t.pumpAndSettle();
    await t.tap(find.text('Thêm 1 việc'));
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
      final routes = _paymentRoutes();
      await bootWithFakeApi(routes, signIn: false);
      final repo = _PayRepo(_PaymentApi(routes));
      await t.pumpWidget(uiApp(Scaffold(
        body: ChangeOrdersTab(projectId: 'p1', isContractor: contractor, canCreate: contractor, repo: repo),
      )));
      await t.pumpAndSettle();
      expect(find.text('Trả một phần'), findsOneWidget);
      expect(find.text('Còn thiếu 1.000.000 đ'), findsOneWidget);
      expect(find.text('QR đã đổi sang phần còn thiếu'), findsOneWidget);
      expect(find.text('Đã nhận tiền mặt'), contractor ? findsOneWidget : findsNothing);
      expect(find.byKey(const Key('co-cash-REQB')), findsNothing);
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

  const gps = GeoPoint(21.028, 105.834);
  const address = '12 Tràng Tiền, Hà Nội';
  const location = {'lat': 21.028, 'lng': 105.834, 'addressText': address, 'provider': 'fake'};
  const reverse = '/v1/geo/reverse?lat=21.028&lng=105.834';
  const cashPath = 'POST /v1/bank-transfers/REQA/cash';

  testWidgets('G4 [3]: gửi địa chỉ với toạ độ GPS và mở ghim từ lịch sử tiền mặt', (t) async {
    Json? posted;
    var payment = _payment('REQA', 'pending', 1000000, 0, []);
    await _openPayment(t, {
      '/v1/projects/p1/change-orders': (_) => {
        'items': [_manual('co3', 3, payment)],
      },
      reverse: (_) => {
        'place': {...location, 'lat': 21.029, 'placeId': 'nearby'},
      },
      cashPath: (body) {
        posted = body as Json;
        return payment = _payment('REQA', 'paid', 1000000, 1000000, [
          {..._tx('cash1', 1000000), 'method': 'cash', 'location': posted!['location']},
        ]);
      },
    }, locate: () async => gps);
    await t.tap(find.byKey(const Key('co-cash-REQA')));
    await t.pumpAndSettle();
    expect(find.text('📍 $address'), findsOneWidget);
    await t.tap(find.text('Đổi'));
    await t.pumpAndSettle();
    expect(t.widget<LocationPickerDialog>(find.byType(LocationPickerDialog)).initial?.point, gps);
    await t.tap(find.text('Huỷ').last);
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('co-cash-note')), 'Nhận tại nhà');
    await t.tap(find.byKey(const Key('co-cash-save')));
    await t.pumpAndSettle();
    expect(posted, {'full': true, 'note': 'Nhận tại nhà', 'photoIds': [], 'location': location});
    await checkCashLocation(t, const Place(point: gps, addressText: address));
  });

  testWidgets('G4 [3]: bỏ địa điểm tự điền thì không gửi location', (t) async {
    Json? posted;
    await _openPayment(t, {
      ..._paymentRoutes(),
      reverse: (_) => {'place': location},
      cashPath: (body) => posted = body as Json,
    }, locate: () async => gps);
    await t.tap(find.byKey(const Key('co-cash-REQA')));
    await t.pumpAndSettle();
    await t.tap(find.text('Bỏ'));
    await t.pumpAndSettle();
    expect(find.text('📍 $address'), findsNothing);
    expect(find.text('Chọn trên bản đồ'), findsOneWidget);
    await t.enterText(find.byKey(const Key('co-cash-note')), 'Đã nhận');
    await t.tap(find.byKey(const Key('co-cash-save')));
    await t.pumpAndSettle();
    expect(posted, {'full': true, 'note': 'Đã nhận', 'photoIds': []});
  });

  testWidgets('G4 [3]: xác nhận lúc GPS chưa xong, kết quả muộn không sửa giao dịch', (t) async {
    final pending = Completer<GeoPoint>();
    Json? posted;
    await _openPayment(t, {
      ..._paymentRoutes(),
      reverse: (_) => fail('Không dò địa chỉ khi hộp nhận tiền đã đóng'),
      cashPath: (body) => posted = body as Json,
    }, locate: () => pending.future);
    await t.tap(find.byKey(const Key('co-cash-REQA')));
    await t.pumpAndSettle();
    expect(find.text('Đang lấy vị trí…'), findsOneWidget);
    await t.enterText(find.byKey(const Key('co-cash-note')), 'Đã nhận');
    await t.tap(find.byKey(const Key('co-cash-save')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('co-cash-save')), findsNothing);
    pending.complete(gps);
    await t.pumpAndSettle();
    expect(posted, {'full': true, 'note': 'Đã nhận', 'photoIds': []});
  });

  testWidgets('G4 [3]: chọn trên bản đồ khi đang đợi GPS, kết quả muộn không ghi đè', (t) async {
    final pending = Completer<GeoPoint>();
    final pin = MapConfig.hanoi;
    Json? posted;
    await _openPayment(t, {
      ..._paymentRoutes(),
      '/v1/geo/reverse?lat=${pin.lat}&lng=${pin.lng}': (_) => {
        'place': {'lat': pin.lat, 'lng': pin.lng, 'addressText': 'Điểm đã chọn'},
      },
      reverse: (_) => {'place': location},
      cashPath: (body) => posted = body as Json,
    }, locate: () => pending.future);
    await t.tap(find.byKey(const Key('co-cash-REQA')));
    await t.pumpAndSettle();
    await t.tap(find.text('Chọn trên bản đồ'));
    await t.pumpAndSettle();
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    pending.complete(gps);
    await t.pumpAndSettle();
    expect(find.text('📍 Điểm đã chọn'), findsOneWidget);
    await t.enterText(find.byKey(const Key('co-cash-note')), 'Đã nhận');
    await t.tap(find.byKey(const Key('co-cash-save')));
    await t.pumpAndSettle();
    expect(posted!['location'], {'lat': pin.lat, 'lng': pin.lng, 'addressText': 'Điểm đã chọn'});
  });

  testWidgets('G4 [7], [3]: từ chối GPS vẫn ghi được khi có bằng chứng và tải lại lịch sử', (t) async {
    final transfer = {..._tx('t1', 1000000), 'method': 'transfer'};
    var payment = _payment('REQA', 'partial', 2000000, 1000000, [transfer]);
    Object? posted;
    final api = await _openPayment(t, {
      '/v1/projects/p1/change-orders': (_) => {
        'items': [_manual('co3', 3, payment)],
      },
      'POST /v1/bank-transfers/REQA/cash': (body) {
        posted = body;
        return payment = _payment('REQA', 'paid', 2000000, 2000000, [
          transfer,
          {..._tx('cash1', 1000000), 'method': 'cash', 'note': 'Nhận tại nhà'},
        ]);
      },
    });
    await t.tap(find.byKey(const Key('co-cash-REQA')));
    await t.pumpAndSettle();
    expect(find.text('Toàn bộ (1.000.000 đ)'), findsOneWidget);
    expect(find.textContaining('Không lấy được vị trí'), findsOneWidget);
    expect(find.text('Chọn trên bản đồ'), findsOneWidget);
    expect(find.text('Số tiền'), findsNothing);
    final save = find.byKey(const Key('co-cash-save'));
    final note = find.byKey(const Key('co-cash-note'));
    await t.enterText(note, '   ');
    await t.tap(save);
    await t.pumpAndSettle();
    expect(find.text('Cần ghi chú hoặc ảnh'), findsOneWidget);
    expect(api.writes, isEmpty);
    await t.enterText(note, ' Nhận tại nhà ');
    await t.pumpAndSettle();
    await t.tap(save);
    await t.pumpAndSettle();
    expect(api.writes, ['POST /v1/bank-transfers/REQA/cash']);
    expect(posted, {'full': true, 'note': 'Nhận tại nhà', 'photoIds': []});
    expect(find.byKey(const Key('co-cash-REQA')), findsNothing);
    expect(find.byKey(const Key('co-receipt-REQA')), findsOneWidget);
    expect(find.text('Tiền mặt'), findsOneWidget);
    expect(find.text('Nhận tại nhà'), findsOneWidget);
    expect(find.text('Chuyển khoản'), findsOneWidget);
    Color? background(String id) =>
        (t.widget<Container>(find.byKey(Key('co-transaction-$id'))).decoration as BoxDecoration).color;
    expect(background('cash1'), Colors.blue.shade50);
    expect(background('t1'), Colors.green.shade50);
  });

  testWidgets('G4 [7], [3]: nhận một phần, kiểm tra giới hạn và thử lại ảnh khi không dò được địa chỉ', (t) async {
    Object? posted;
    final transfer = _tx('t1', 1000000);
    var payment = _payment('REQA', 'partial', 2000000, 1000000, [transfer]);
    final api = await _openPayment(t, {
      reverse: (_) => {'place': null},
      '/v1/projects/p1/change-orders': (_) => {
        'items': [_manual('co3', 3, payment)],
      },
      'POST /v1/bank-transfers/REQA/cash': (body) {
        posted = body;
        return payment = _payment('REQA', 'partial', 2000000, 1350000, [
          transfer,
          {
            ..._tx('cash2', 350000),
            'method': 'cash',
            'photos': [
              {'id': 'proof1', 'thumbUrl': 'https://example.test/proof1.jpg'},
            ],
          },
        ]);
      },
    }, locate: () async => gps);
    await t.tap(find.byKey(const Key('co-cash-REQA')));
    await t.pumpAndSettle();
    expect(find.textContaining('Không lấy được vị trí'), findsOneWidget);
    await t.tap(find.widgetWithText(CheckboxListTile, 'Toàn bộ (1.000.000 đ)'));
    await t.pumpAndSettle();
    final amount = find.byType(TextField).first;
    final save = find.byKey(const Key('co-cash-save'));
    for (final value in ['0', '1000001']) {
      await t.enterText(amount, value);
      await t.pumpAndSettle();
      expect(find.text('Nhập từ 1 đ đến 1.000.000 đ'), findsOneWidget);
      await t.ensureVisible(save);
      await t.pumpAndSettle();
      await t.tap(save);
      expect(api.writes, isEmpty);
    }
    await t.enterText(amount, '350000');
    await t.pumpAndSettle();
    expect(find.text('350.000'), findsOneWidget);
    final controller = t.widget<PhotoAttachField>(find.byType(PhotoAttachField)).controller;
    expect(controller.max, 5);
    api.failUpload = true;
    await controller.uploads.start([UploadFile('proof.jpg', Uint8List(1))], label: 'Ảnh');
    await t.pumpAndSettle();
    await t.tap(save);
    await t.pumpAndSettle();
    expect(find.text('Hãy tải lại hoặc bỏ ảnh bị lỗi trước khi lưu'), findsOneWidget);
    expect(api.writes, isEmpty);
    api.failUpload = false;
    await t.tap(find.byKey(const Key('upload-retry-0')));
    await t.pumpAndSettle();
    await t.tap(save);
    await t.pumpAndSettle();
    expect(posted, {'full': false, 'amountVnd': 350000, 'photoIds': ['proof1']});
    expect(api.writes, ['POST /v1/bank-transfers/REQA/cash']);
    expect(find.text('Chuyển toàn bộ (650.000 đ)'), findsOneWidget);
    final thumb = find.byKey(const Key('thumb-proof1'));
    await t.ensureVisible(thumb);
    await t.pumpAndSettle();
    await t.tap(thumb);
    await t.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
  });

  testWidgets('G4 [7]: giữ ghi chú trong hộp khi gateway từ chối ghi tiền mặt', (t) async {
    final api = await _openPayment(t, _paymentRoutes());
    api.rejectCash = true;
    await t.tap(find.byKey(const Key('co-cash-REQA')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('co-cash-note')), 'Đã nhận tại công trình');
    await t.tap(find.byKey(const Key('co-cash-save')));
    await t.pumpAndSettle();
    expect(find.text('Yêu cầu đã thanh toán đủ hoặc đã huỷ'), findsOneWidget);
    expect(find.text('Đã nhận tại công trình'), findsOneWidget);
  });

  testWidgets('G4 [7]: khách đổi QR một phần sau 400 ms, không dùng mã cũ hay gửi số tiền sai', (t) async {
    final api = await _openPayment(t, _paymentRoutes(), contractor: false);
    const path = '/v1/bank-transfers/REQA/qr.svg';
    expect(api.qrPaths, [path]);
    final full = find.widgetWithText(CheckboxListTile, 'Chuyển toàn bộ (1.000.000 đ)');
    await t.ensureVisible(full);
    await t.pumpAndSettle();
    await t.tap(full);
    await t.pumpAndSettle();
    expect(find.byType(SvgPicture), findsNothing);
    final amount = find.byType(TextField);
    await t.enterText(amount, '45000');
    await t.pump(const Duration(milliseconds: 300));
    await t.enterText(amount, '450000');
    await t.pump(const Duration(milliseconds: 399));
    expect(api.qrPaths, [path]);
    await t.pump(const Duration(milliseconds: 1));
    await t.pumpAndSettle();
    expect(api.qrPaths, [path, '$path?amount=450000']);
    expect(find.byType(SvgPicture), findsOneWidget);
    await t.enterText(amount, '1000001');
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byType(SvgPicture), findsNothing);
    expect(api.qrPaths, hasLength(2));
    await t.tap(full);
    await t.pumpAndSettle();
    expect(api.qrPaths, [path, '$path?amount=450000', path]);
    expect(find.byType(SvgPicture), findsOneWidget);
  });
}
