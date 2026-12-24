import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/cupertino.dart' show CupertinoDialogAction;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/common/widgets/on_behalf_dialog.dart';
import 'package:handoff_mobile/src/core/di/injector.dart';
import 'package:handoff_mobile/src/core/network/api_client.dart';
import 'package:handoff_mobile/src/core/network/api_exception.dart';
import 'package:handoff_mobile/src/core/photos/project_photos_repository.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/acceptance/acceptance_tab.dart';
import 'package:handoff_mobile/src/features/acceptance/review_section.dart' show ReviewRepository;
import 'package:handoff_mobile/src/features/acceptance/warranty_section.dart' show WarrantyRepository;
import 'package:handoff_mobile/src/features/change_orders/change_orders_tab.dart';
import 'package:handoff_mobile/src/features/payments/data/payments_repository.dart' show PaymentsRepository;
import 'package:handoff_mobile/src/features/payments/presentation/payments_tab.dart';
import 'package:handoff_mobile/src/features/quotes/data/quotes_repository.dart' show QuotesRepository;
import 'package:handoff_mobile/src/features/quotes/presentation/quote_detail_screen.dart';
import 'package:handoff_mobile/src/features/quotes/presentation/quotes_tab.dart';

import 'helpers/samples.dart';
import 'helpers/ui.dart';

const _evidence = <String, dynamic>{
  'confirmedOn': '2024-02-29',
  'note': 'Đồng ý qua điện thoại',
  'photos': [
    {'id': 'a', 'thumbUrl': 'https://example.test/thumb', 'url': 'https://example.test/original'},
  ],
};

/// F1 [4]: giữ repository thật, chỉ giả lập mạng và luồng sự kiện thanh toán.
class _Api implements ApiClient {
  final reads = <String>[];
  final writes = <(String, Object?)>[];
  final kinds = <String>[];
  final lists = <String, List<Json>>{};
  bool conflict = false;
  bool uploadFailed = false;
  Json quote = sampleQuote(status: 'sent');

  @override
  Future<Result<T>> get<T>(String path, T Function(dynamic) parse) async {
    reads.add(path);
    return Ok(parse(path == '/v1/quotes/q1' ? quote : <String, dynamic>{'items': lists[path] ?? <Json>[]}));
  }

  @override
  Future<Result<T>> post<T>(String path, Object? body, T Function(dynamic) parse) async {
    writes.add((path, body));
    if (conflict) return const Err(ApiException('CONFLICT', 'Trạng thái đã đổi', status: 409));
    if (path.endsWith('/revise')) return Ok(parse(sampleQuote(id: 'q2', version: 2)));
    if (path.endsWith('/send')) return Ok(parse(sampleQuote(id: 'q2', version: 2, status: 'sent')));
    return Ok(parse({...quote, 'status': 'approved', 'onBehalf': (body as Json)['onBehalf']}));
  }

  @override
  Future<Result<T>> upload<T>(
    String path, {
    required Map<String, String> fields,
    required List<(List<int>, String)> files,
    required T Function(dynamic) parse,
    void Function(double)? onProgress,
    CancelToken? cancelToken,
  }) async {
    expect(path, '/v1/projects/p1/photos');
    kinds.add(fields['kind']!);
    if (uploadFailed) return const Err(ApiException('NETWORK', 'Lỗi tải ảnh'));
    return Ok(
      parse({
        'items': [
          {'id': 'a', 'thumbUrl': 'https://example.test/a'},
        ],
      }),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orders extends ChangeOrdersRepository {
  _Orders(super.api);
  final events = StreamController<Json>();
  @override
  Stream<Json> paymentEvents(String projectId) => events.stream;
}

Future<void> _open(WidgetTester t, Widget child) async {
  t.view.physicalSize = const Size(375, 812) * t.view.devicePixelRatio;
  addTearDown(t.view.resetPhysicalSize);
  await t.pumpWidget(uiApp(Scaffold(body: child)));
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, Finder target) async {
  await t.ensureVisible(target);
  await t.pump();
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<void> _confirm(WidgetTester t, String key, {bool payment = false}) async {
  await _tap(t, find.byKey(Key(key)));
  expect(t.widget<OnBehalfDialog>(find.byType(OnBehalfDialog)).payment, payment);
  await t.enterText(find.byKey(const Key('on-behalf-note')), '  Gọi điện  ');
  await _tap(t, find.byKey(const Key('on-behalf-submit')));
}

void main() {
  late _Api api;
  late _Orders orders;
  const milestones = '/v1/projects/p1/milestones';
  const changes = '/v1/projects/p1/change-orders';
  const punch = '/v1/projects/p1/punch-items';
  const order = {'id': 'c', 'seq': 1, 'reason': 'Sơn thêm', 'status': 'sent'};
  const due = {'id': 'm', 'seq': 1, 'name': 'Đợt 1', 'amountVnd': 100000, 'status': 'due'};

  setUp(() {
    api = _Api();
    orders = _Orders(api);
    getIt
      ..registerSingleton(BackgroundTasks())
      ..registerSingleton(SwrCache())
      ..registerSingleton(QuotesRepository(api))
      ..registerSingleton(PaymentsRepository(api))
      ..registerSingleton(AcceptanceRepository(api))
      ..registerSingleton(WarrantyRepository(api))
      ..registerSingleton(ReviewRepository(api))
      ..registerSingleton(ProjectPhotosRepository(api));
  });
  tearDown(() async {
    orders.events.close();
    await getIt.reset();
  });

  void expectPost(String path) {
    final today = DateTime.now().toUtc().add(const Duration(hours: 7)).toIso8601String().substring(0, 10);
    expect(api.writes.single.$1, path);
    expect(api.writes.single.$2, {
      'onBehalf': {'confirmedOn': today, 'note': 'Gọi điện'},
    });
  }

  testWidgets('E5 thợ duyệt báo giá thay, hiện nhãn ngay', (t) async {
    await _open(t, QuoteDetailScreen(quote: api.quote, isContractor: true));
    await _confirm(t, 'quote-on-behalf');
    expectPost('/v1/quotes/q1/approve');
    expect(find.byType(OnBehalfLabel), findsOneWidget);
    expect(find.byKey(const Key('quote-edit-sent')), findsNothing);
  });

  testWidgets('E1 mở từ tab dự án, sửa xong gửi thẳng bản mới dù tab đã dựng lại', (t) async {
    api.lists['/v1/projects/p1/quotes'] = [api.quote];
    var generation = 0;
    await _open(
      t,
      StatefulBuilder(
        builder: (_, rebuild) => QuotesTab(
          key: ValueKey(generation),
          projectId: 'p1',
          isContractor: true,
          onChanged: () => rebuild(() => generation++),
        ),
      ),
    );
    await _tap(t, find.byKey(const Key('quote-q1')));
    await _tap(t, find.byKey(const Key('quote-edit-sent')));
    await _tap(t, find.widgetWithText(CupertinoDialogAction, 'Sửa'));
    await _tap(t, find.byKey(const Key('quote-send')));
    await _tap(t, find.widgetWithText(CupertinoDialogAction, 'Gửi'));
    expect(generation, 2);
    expect(api.writes.map((entry) => entry.$1), ['/v1/quotes/q1/revise', '/v1/quotes/q2/send']);
  });

  for (final conflict in [false, true]) {
    testWidgets('E1 huỷ không ghi, Sửa mở nháp mới hoặc đọc lại nếu 409 ($conflict)', (t) async {
      await _open(t, QuoteDetailScreen(quote: api.quote, isContractor: true));
      final edit = find.byKey(const Key('quote-edit-sent'));
      await _tap(t, edit);
      expect(find.text('Bản đã gửi sẽ không duyệt được nữa.'), findsOneWidget);
      await _tap(t, find.widgetWithText(CupertinoDialogAction, 'Huỷ'));
      expect(api.writes, isEmpty);
      api.conflict = conflict;
      api.quote = sampleQuote(status: 'approved');
      await _tap(t, edit);
      await _tap(t, find.widgetWithText(CupertinoDialogAction, 'Sửa'));
      expect(api.writes.single.$1, '/v1/quotes/q1/revise');
      expect(api.writes.single.$2, isEmpty);
      expect(edit, findsNothing);
      if (conflict) {
        expect(api.reads, ['/v1/quotes/q1']);
        expect(find.text('Trạng thái đã đổi'), findsOneWidget);
        expect(find.byKey(const Key('quote-save')), findsNothing);
      } else {
        expect(find.text('Báo giá v2'), findsOneWidget);
        expect(find.byKey(const Key('quote-title')), findsOneWidget);
      }
    });

    testWidgets('F3 thợ duyệt thay, tải lại cả khi 409 ($conflict)', (t) async {
      api.lists[changes] = [order];
      api.conflict = conflict;
      await _open(t, ChangeOrdersTab(projectId: 'p1', isContractor: true, repo: orders));
      await _confirm(t, 'co-on-behalf-c');
      expectPost('/v1/change-orders/c/approve');
      expect(api.reads, [changes, changes]);
      if (conflict) expect(find.text('Trạng thái đã đổi'), findsOneWidget);
    });

    testWidgets('G2 chỉ thợ nhận tiền đợt tới hạn ngoài G4, tải lại cả khi 409 ($conflict)', (t) async {
      api.lists[milestones] = [
        {...due, 'changeOrderId': 'c', 'status': conflict ? 'overdue' : 'due'},
        {...due, 'id': 'up', 'status': 'upcoming'},
        {
          ...due,
          'id': 'g4',
          'changeOrderId': 'g4',
          'hasTransferRequest': true,
          'status': conflict ? 'client_paid' : 'due',
        },
      ];
      api.conflict = conflict;
      await _open(t, const PaymentsTab(projectId: 'p1', isContractor: true));
      expect(find.byType(OnBehalfButton), findsOneWidget);
      // G4: khách đã tự báo trả thì đối soát không tự đóng đợt nữa, thợ vẫn phải xác nhận được.
      expect(find.textContaining('thẻ thanh toán phát sinh'), conflict ? findsNothing : findsOneWidget);
      expect(find.text('Đã nhận'), conflict ? findsOneWidget : findsNothing);
      await _confirm(t, 'pay-on-behalf-m', payment: true);
      expectPost('/v1/milestones/m/pay');
      expect(api.reads, [milestones, milestones]);
      if (conflict) expect(find.text('Trạng thái đã đổi'), findsOneWidget);
    });

    testWidgets('H1 bàn giao tải lại cả dự án và lỗi khi 409 ($conflict)', (t) async {
      var changed = 0;
      api.conflict = conflict;
      await _open(
        t,
        AcceptanceTab(
          projectId: 'p1',
          isContractor: true,
          project: const {'status': 'acceptance'},
          onChanged: () => changed++,
        ),
      );
      await _confirm(t, 'handover-on-behalf');
      expectPost('/v1/projects/p1/handover');
      expect(changed, 1);
      expect(api.reads, [punch, punch]);
      if (conflict) expect(find.text('Trạng thái đã đổi'), findsOneWidget);
    });
  }

  testWidgets('G4 khách vẫn báo đã trả, không có nút của thợ', (t) async {
    api.lists[milestones] = [
      {...due, 'hasTransferRequest': true},
    ];
    await _open(t, const PaymentsTab(projectId: 'p1', isContractor: false));
    expect(find.text('Đã trả'), findsOneWidget);
    expect(find.byType(OnBehalfButton), findsNothing);
    expect(find.textContaining('thẻ thanh toán phát sinh'), findsNothing);
  });

  testWidgets('H1 đang có lỗi mở thì chưa thể xác nhận thay', (t) async {
    api.lists[punch] = [
      {'seq': 1, 'reopenCount': 0, 'status': 'open', 'note': 'Cần sơn lại'},
    ];
    await _open(t, const AcceptanceTab(projectId: 'p1', isContractor: true, project: {'status': 'acceptance'}));
    expect(t.widget<OnBehalfButton>(find.byType(OnBehalfButton)).disabled, isTrue);
  });

  for (final contractor in [true, false]) {
    testWidgets('Cả bốn màn cho xem ghi chú, ảnh và ngày đồng ý (thợ $contractor)', (t) async {
      api.lists[milestones] = [
        {...due, 'status': 'confirmed', 'onBehalf': _evidence},
      ];
      api.lists[changes] = [
        {...order, 'status': 'approved', 'onBehalf': _evidence},
      ];
      for (final page in [
        QuoteDetailScreen(
          quote: {
            ...sampleQuote(status: 'approved'),
            'onBehalf': _evidence,
          },
          isContractor: contractor,
        ),
        ChangeOrdersTab(projectId: 'p1', isContractor: contractor, repo: orders),
        PaymentsTab(projectId: 'p1', isContractor: contractor),
        AcceptanceTab(
          projectId: 'p1',
          isContractor: contractor,
          project: const {'status': 'warranty', 'handoverOnBehalf': _evidence},
        ),
      ]) {
        await _open(t, page);
        expect(find.byType(OnBehalfButton), findsNothing);
        expect(find.text('Thợ xác nhận thay, khách đồng ý ngày 29/02/2024'), findsOneWidget);
        await _tap(t, find.byType(OnBehalfLabel));
        expect(find.text(_evidence['note'] as String), findsOneWidget);
        await _tap(t, find.byKey(const Key('thumb-a')));
        expect(find.byType(InteractiveViewer), findsOneWidget);
        await t.pumpWidget(const SizedBox.shrink());
      }
    });
  }

  for (final kind in ['payment', 'handover']) {
    testWidgets('Chụp bằng chứng $kind, chặn ảnh lỗi và gửi id sau khi thử lại', (t) async {
      final file = UploadFile(
        'a.png',
        base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII='),
      );
      Json? input;
      await _open(
        t,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              input = await AppBottomSheet.show<Json>(
                context,
                builder: (_) => OnBehalfDialog(
                  projectId: 'p1',
                  title: 'Gửi',
                  subject: 'Thử ảnh',
                  payment: kind == 'payment',
                  camera: (_) async => [file],
                ),
              );
            },
            child: const Text('Mở'),
          ),
        ),
      );
      await _tap(t, find.text('Mở'));
      await _tap(t, find.byKey(const Key('on-behalf-date')));
      final picker = t.widget<CalendarDatePicker>(find.byType(CalendarDatePicker));
      expect(picker.initialDate, picker.lastDate);
      Navigator.of(t.element(find.byType(CalendarDatePicker))).pop(DateTime(2024, 2, 29));
      await t.pumpAndSettle();
      final camera = find.byKey(const Key('photo-camera'));
      api.uploadFailed = true;
      await _tap(t, camera);
      expect(api.kinds, [kind]);
      final submit = find.byKey(const Key('on-behalf-submit'));
      expect(t.widget<AppButton>(submit).isButtonDisabled, isTrue);
      api.uploadFailed = false;
      await _tap(t, find.text('Thử lại'));
      expect(api.kinds, [kind, kind]);
      expect(find.text('Chụp tiếp'), findsOneWidget);
      await _tap(t, submit);
      expect(input, {
        'confirmedOn': '2024-02-29',
        'photoIds': ['a'],
      });
    });
  }
}
