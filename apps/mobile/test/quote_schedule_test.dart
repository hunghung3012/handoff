import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoDialogAction;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/quotes/data/quotes_repository.dart';
import 'package:handoff_mobile/src/features/quotes/presentation/quote_detail_screen.dart';
import 'package:handoff_mobile/src/features/schedule/data/schedule_repository.dart';
import 'package:handoff_mobile/src/features/schedule/domain/schedule.dart';
import 'package:handoff_mobile/src/features/schedule/presentation/quote_schedule_draft.dart';

import 'helpers/fake_api.dart';
import 'helpers/samples.dart';
import 'helpers/ui.dart';

const _start = '2026-12-21';
const _preview = 'POST /v1/quotes/q1/schedule-preview';
const _config = {'workers': 2, 'workSunday': false, 'freeTasks': []};
const _terms = {'startDate': _start, 'schedule': _config};
const _delay = Duration(milliseconds: 400);

Json _plan(Json body, {String end = '2026-12-25', int lines = 2}) {
  final free = {for (final t in body['freeTasks']) 'free:${t['id']}': t};
  final order = body['order'] ?? [for (var i = 0; i < lines; i++) 'line:$i'];
  return {
    'tasks': [
      for (final ref in order)
        {
          'ref': ref,
          'kind': free[ref]?['kind'] ?? 'work',
          'name': free[ref]?['name'] ?? 'Việc $ref',
          'workers': body['workers'],
          'basis': ref == 'line:0' ? 'norm' : 'default',
          'workDays': body['days']?[ref] ?? free[ref]?['days'] ?? 1,
          'laborCong': ref == 'line:0' ? '1.8' : null,
          'start': _start,
          'end': end,
        },
    ],
    'endDate': end,
    'removedRefs': [],
    'addedRefs': [],
  };
}

class _Delayed implements ScheduleRepository {
  final calls = <Completer<Result<SchedulePreview>>>[];
  @override
  Future<Result<SchedulePreview>> preview(String quoteId, String startDate, ScheduleOptions options) {
    final call = Completer<Result<SchedulePreview>>();
    calls.add(call);
    return call.future;
  }

  @override
  noSuchMethod(Invocation i) => throw UnimplementedError();
}

Finder _key(String name) => find.byKey(Key(name));

/// F1 [7]: màn báo giá với repository thật và gateway giả.
class _Screen {
  final previews = <Json>[];
  final saves = <Json>[];
  late FakeApi api;

  Future<void> open(
    WidgetTester t, {
    Json terms = _terms,
    bool contractor = true,
    bool fail = false,
    Json Function(Json body)? plan,
  }) async {
    t.view.physicalSize = const Size(390, 844) * t.view.devicePixelRatio;
    addTearDown(t.view.resetPhysicalSize);
    var quote = sampleQuote(terms: terms, status: contractor ? 'draft' : 'sent');
    api = await bootWithFakeApi({
      if (!fail)
        _preview: (body) {
          previews.add(body as Json);
          return plan?.call(body) ?? _plan(body);
        },
      'PATCH /v1/quotes/q1': (body) {
        saves.add((body as Json)['terms']);
        return quote = {
          ...quote,
          'terms': {...quote['terms'] as Json, ...saves.last},
        };
      },
      'POST /v1/quotes/q1/send': (_) => {...quote, 'status': 'sent'},
    }, signIn: false);
    await t.pumpWidget(uiApp(QuoteDetailScreen(quote: quote, isContractor: contractor)));
    await t.pump();
  }
}

Future<void> _tap(WidgetTester t, Finder finder) async {
  await t.ensureVisible(finder);
  await t.pump();
  await t.tap(finder);
  await t.pumpAndSettle();
}

Future<void> _send(WidgetTester t) async {
  await _tap(t, _key('quote-send'));
  await _tap(t, find.widgetWithText(CupertinoDialogAction, 'Gửi'));
}

void main() {
  testWidgets('F1 [7] repository đọc lịch trống, tạo từ preview, thêm, sửa và xoá việc', (t) async {
    const path = '/v1/projects/p1/schedule';
    const taskPath = '/v1/schedule-tasks/t1';
    const dates = {'start': _start, 'end': _start, 'workers': 2};
    const free = {'ref': 'free:a', 'name': 'Chờ khô', 'kind': 'wait', ...dates};
    const extra = {'kind': 'free', 'name': 'Vệ sinh', 'dayKind': 'work', ...dates};
    final line = {...dates, 'ref': 'line:0', 'name': 'Sơn', 'basis': 'norm', 'laborCong': '1.2'};
    final stored = {...line, 'kind': 'line', 'dayKind': 'work', 'id': 't0', 'status': 'doing', 'percent': 25};
    Json view(List<Json> tasks) => {
      'schedule': {
        'id': 's1',
        'projectId': 'p1',
        'quoteId': 'q1',
        'workers': 2,
        'workSunday': false,
        'revision': 1,
        'tasks': tasks,
      },
      'unscheduledChangeOrders': [
        {'id': 'c1', 'seq': 1, 'reason': 'Bổ sung', 'deltaVnd': 100},
      ],
    };
    var reads = 0;
    final api = await bootWithFakeApi({
      'GET $path': (_) => reads++ == 0 ? {'schedule': null} : view([stored]),
      'POST $path': (body) {
        expect(body, {
          'quoteId': 'q1',
          'workers': 2,
          'workSunday': false,
          'tasks': [
            {'ref': 'line:0', ...dates},
            free,
          ],
        });
        return view([
          stored,
          {...free, 'id': 't1', 'kind': 'free', 'dayKind': 'wait', 'basis': 'manual'},
        ]);
      },
      'POST $path/tasks': (body) {
        expect(body, extra);
        return view([stored]);
      },
      'PATCH $taskPath': (body) {
        expect(body, {'done': true});
        return view([stored]);
      },
      'DELETE $taskPath': (_) => view([stored]),
    }, signIn: false);
    final repo = ScheduleRepository(api);
    expect(((await repo.get('p1')) as Ok).value, isNull);
    final created = await repo.create(
      'p1',
      quoteId: 'q1',
      workers: 2,
      workSunday: false,
      tasks: [
        ScheduleTask.fromJson({...line, 'kind': 'work', 'workDays': 1}),
        ScheduleTask.fromJson({...free, 'workDays': 1, 'basis': 'manual'}),
      ],
    );
    final schedule = (created as Ok<ProjectSchedule>).value;
    expect(schedule.tasks.first.percent, 25);
    expect(schedule.tasks.last.dayKind, 'wait');
    expect(schedule.unscheduledChangeOrders.single['id'], 'c1');
    expect(await repo.addTask('p1', extra), isA<Ok<ProjectSchedule>>());
    expect(await repo.updateTask('t1', {'done': true}), isA<Ok<ProjectSchedule>>());
    expect(await repo.deleteTask('p1', 'missing'), isA<Err<ProjectSchedule?>>());
    expect(reads, 1);
    final deleted = await repo.deleteTask('p1', 't1');
    expect((deleted as Ok<ProjectSchedule?>).value!.tasks.single.id, 't0');
    expect(reads, 2);
  });

  testWidgets('F1 [7] đợi lần gõ cuối, bỏ phản hồi chậm và huỷ khi xoá số thợ', (t) async {
    final repo = _Delayed();
    final draft = QuoteScheduleDraft(() => repo, () {})..reset('q1', _start, _config);
    addTearDown(draft.dispose);
    await t.pump(const Duration(milliseconds: 399));
    draft.toggleSunday(true);
    await t.pump(const Duration(milliseconds: 399));
    expect(repo.calls, isEmpty);
    await t.pump(const Duration(milliseconds: 1));
    expect(repo.calls, hasLength(1));
    draft.startChanged('2026-12-22');
    await t.pump(_delay);
    repo.calls.last.complete(Ok(SchedulePreview.fromJson(_plan(_config))));
    await t.pump();
    repo.calls.first.complete(Ok(SchedulePreview.fromJson(_plan(_config, end: '2027-01-01'))));
    await t.pump();
    expect(draft.endDate, '2026-12-25');
    draft.toggleSunday(false);
    await t.pump(_delay);
    draft.workers.clear();
    draft.changed();
    repo.calls.last.complete(Ok(SchedulePreview.fromJson(_plan(_config))));
    await t.pump();
    expect(draft.options, isNull);
    expect(draft.endDate, isNull);
  });

  testWidgets('F1 [7] không ghi đè ngày nhập tay khi đổi số thợ, Chủ nhật và số ngày', (t) async {
    final s = _Screen();
    await s.open(t, terms: {'startDate': _start, 'endDate': '2026-12-31'});
    await t.enterText(_key('schedule-workers'), '101');
    await t.pumpAndSettle();
    expect(find.textContaining('1 đến 100'), findsOneWidget);
    expect(s.previews, isEmpty);
    await t.enterText(_key('schedule-workers'), '2');
    await t.pumpAndSettle();
    expect(s.previews.single, {..._config, 'startDate': _start});
    expect(find.text('1,8 công, 2 thợ'), findsOneWidget);
    expect(find.text('ước lượng'), findsOneWidget);
    await _tap(t, _key('schedule-sunday'));
    await _tap(t, find.byTooltip('Tăng ngày').first);
    expect(s.previews.last['days'], {'line:0': 2});
    expect(s.previews.last['workSunday'], true);
    expect(find.text('Dự kiến xong: 25/12/2026'), findsOneWidget);
    await _tap(t, _key('quote-save'));
    expect(s.saves.single['endDate'], '2026-12-31');
    expect(s.saves.single['schedule'], {
      ..._config,
      'workSunday': true,
      'days': {'line:0': 2},
    });
  });

  testWidgets('F1 [7] để trống ngày xong cho tới khi bấm Dùng ngày này', (t) async {
    final s = _Screen();
    await s.open(t);
    await t.pumpAndSettle();
    expect(find.descendant(of: _key('quote-end'), matching: find.text('Chọn ngày')), findsOneWidget);
    await _tap(t, find.text('Dùng ngày này'));
    await _tap(t, _key('quote-save'));
    expect(s.saves.single['endDate'], '2026-12-25');
  });

  testWidgets('F1 [7] bỏ ref thừa, thêm ref mới vào thứ tự lúc lưu', (t) async {
    final s = _Screen();
    await s.open(
      t,
      terms: {
        ..._terms,
        'schedule': {
          ..._config,
          'order': ['line:8', 'line:0'],
          'days': {'line:8': 3, 'line:0': 2},
          'workersByRef': {'line:8': 1, 'line:0': 2},
        },
      },
      plan: (body) => body['order'].contains('line:8')
          ? {
              ..._plan(_config),
              'removedRefs': ['line:8'],
              'addedRefs': ['line:1'],
            }
          : _plan(body),
    );
    await t.pumpAndSettle();
    expect(find.text('Dự toán đã đổi, app đã cập nhật danh sách việc'), findsOneWidget);
    await _tap(t, _key('quote-save'));
    expect(s.saves.single['schedule'], {
      ..._config,
      'order': ['line:0', 'line:1'],
      'days': {'line:0': 2},
      'workersByRef': {'line:0': 2},
    });
    expect(s.previews.last.toString(), isNot(contains('line:8')));
    expect(s.saves.single['endDate'], '');
  });

  testWidgets('F1 [8] xoá số thợ gửi null khi đã lưu cấu hình lịch', (t) async {
    final s = _Screen();
    await s.open(t);
    await t.pumpAndSettle();
    await t.enterText(_key('schedule-workers'), '');
    await _tap(t, _key('quote-save'));
    expect(s.saves.single, containsPair('schedule', null));
    expect(find.text('Dùng ngày này'), findsNothing);
  });

  testWidgets('F1 [7] không có số thợ, lưu và gửi không kèm schedule', (t) async {
    final s = _Screen();
    await s.open(t, terms: {});
    await t.enterText(_key('quote-title'), 'Sơn nhà');
    await _send(t);
    expect(s.saves.single.containsKey('schedule'), false);
    expect(s.api.writes, ['PATCH /v1/quotes/q1', 'POST /v1/quotes/q1/send']);
  });

  testWidgets('F1 [10] có số thợ mà thiếu ngày bắt đầu thì nhắc chọn ngày, công tắc tắt có nền xám', (t) async {
    final s = _Screen();
    await s.open(t, terms: {});
    expect(find.text('Chọn ngày bắt đầu để tính ngày.'), findsNothing);
    await t.enterText(_key('schedule-workers'), '2');
    await t.pumpAndSettle();
    expect(find.text('Chọn ngày bắt đầu để tính ngày.'), findsOneWidget);
    final sunday = t.widget<Switch>(_key('schedule-sunday'));
    expect(sunday.value, isFalse);
    expect(sunday.inactiveTrackColor, ColorName.grayAA);
  });

  testWidgets('F1 [7] lỗi xem thử tại chỗ, thử lại được, không cản lưu và gửi', (t) async {
    final s = _Screen();
    await s.open(t, fail: true);
    await t.pumpAndSettle();
    await _tap(t, find.text('Thử lại'));
    expect(s.api.writes, [_preview, _preview]);
    await _tap(t, _key('schedule-sunday'));
    await _send(t);
    expect(s.saves.single['schedule']['workSunday'], true);
    expect(s.api.writes.last, 'POST /v1/quotes/q1/send');
  });

  testWidgets('F1 [7] thu gọn, kéo tay nắm đổi thứ tự và giảm ngày', (t) async {
    final s = _Screen();
    await s.open(t, plan: (body) => _plan(body, lines: 4));
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.drag_handle), findsNWidgets(3));
    await _tap(t, find.text('Xem tất cả (4 việc)'));
    expect(find.byIcon(Icons.drag_handle), findsNWidgets(4));
    final handle = find.byIcon(Icons.drag_handle).first;
    await t.ensureVisible(handle);
    await t.pump();
    await t.timedDrag(handle, const Offset(0, 56), const Duration(milliseconds: 450));
    await t.pumpAndSettle();
    await t.pump(_delay);
    await t.pumpAndSettle();
    expect(s.previews.last['order'], ['line:1', 'line:0', 'line:2', 'line:3']);
    await _tap(t, find.byTooltip('Tăng ngày').first);
    await _tap(t, find.byTooltip('Giảm ngày').first);
    expect(s.previews.last['days'], {'line:1': 1});
    await _tap(t, find.text('Thu gọn'));
    expect(find.byIcon(Icons.drag_handle), findsNWidgets(3));
  });

  testWidgets('F1 [7] chèn việc Chờ vào giữa, chỉnh số ngày rồi xoá', (t) async {
    final s = _Screen();
    await s.open(t);
    await t.pumpAndSettle();
    expect(find.byTooltip('Xoá việc'), findsNothing);
    await _tap(t, _key('schedule-add'));
    expect(find.text('Việc có tính tiền thì thêm trong Dự toán.'), findsOneWidget);
    await _tap(t, _key('free-submit'));
    expect(find.textContaining('Nhập tên việc'), findsOneWidget);
    await t.enterText(_key('free-name'), 'Chờ sơn khô');
    await t.enterText(_key('free-days'), '0');
    await _tap(t, _key('free-submit'));
    expect(find.textContaining('Nhập số ngày'), findsOneWidget);
    await t.enterText(_key('free-days'), '2');
    await _tap(t, find.text('Việc làm'));
    await _tap(t, find.text('Chờ (tính cả ngày nghỉ)').last);
    await _tap(t, find.text('2. Việc line:1'));
    await _tap(t, find.text('1. Việc line:0').last);
    await _tap(t, _key('free-submit'));
    final task = s.previews.last['freeTasks'].single;
    final ref = 'free:${task['id']}';
    expect(task, {'name': 'Chờ sơn khô', 'kind': 'wait', 'days': 2, 'id': task['id']});
    expect(s.previews.last['order'], ['line:0', ref, 'line:1']);
    expect(find.text('Chờ sơn khô'), findsOneWidget);
    await _tap(t, find.descendant(of: _key(ref), matching: find.byTooltip('Tăng ngày')));
    expect(s.previews.last['freeTasks'].single['days'], 3);
    await _tap(t, find.byTooltip('Xoá việc'));
    expect(s.previews.last['freeTasks'], isEmpty);
    expect(s.previews.last['order'], ['line:0', 'line:1']);
    expect(find.text('Chờ sơn khô'), findsNothing);
  });

  testWidgets('F1 [7] khách chỉ xem khoảng ngày và số ngày làm, không tính thử', (t) async {
    final s = _Screen();
    await s.open(t, terms: {..._terms, 'endDate': '2026-12-27'}, contractor: false);
    await t.pump(_delay);
    expect(find.text('Thi công dự kiến: 21/12/2026 - 27/12/2026'), findsOneWidget);
    expect(find.text('6 ngày làm'), findsOneWidget);
    expect(_key('schedule-workers'), findsNothing);
    expect(find.byType(ReorderableDragStartListener), findsNothing);
    expect(s.api.writes, isEmpty);
    expect(
      quoteWorkDays({
        ..._terms,
        'endDate': '2026-12-27',
        'schedule': {'workSunday': true},
      }),
      7,
    );
    expect(quoteWorkDays({'startDate': _start, 'endDate': '2026-12-27'}), isNull);
  });
}
