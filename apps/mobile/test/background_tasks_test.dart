import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/core/network/api_exception.dart';
import 'package:handoff_mobile/src/core/result/result.dart';

void main() {
  group('BackgroundTasks', () {
    test('đếm tác vụ song song, tiến độ chung chỉ khi mọi tác vụ báo %', () async {
      final t = BackgroundTasks();
      final a = Completer<Result<int>>(), b = Completer<Result<int>>();
      late ProgressCallback pa, pb;
      final ra = t.run('A', (p) => (pa = p, a.future).$2, silent: true);
      final rb = t.run('B', (p) => (pb = p, b.future).$2, silent: true);
      expect(t.running.map((x) => x.label), ['A', 'B']);
      expect(t.progress, isNull);
      pa(0.2);
      expect(t.progress, isNull, reason: 'B chưa báo % → chạy liên tục');
      pb(0.6);
      expect(t.progress, closeTo(0.4, 1e-9));
      a.complete(const Ok(1));
      await ra;
      expect(t.isBusy, isTrue);
      b.complete(const Ok(2));
      expect((await rb), isA<Ok<int>>());
      expect(t.isBusy, isFalse);
    });

    test('xong → báo thành công; lỗi → báo lỗi có Thử lại chạy lại đúng tác vụ; ngoại lệ → Err', () async {
      final t = BackgroundTasks();
      final outcomes = <TaskOutcome>[];
      t.outcomes.listen(outcomes.add);
      var calls = 0;
      await t.run('Tải ảnh', (_) async => const Ok(2), success: (n) => 'Đã tải lên $n ảnh');
      await t.run('Tải logo', (_) async => ++calls == 1 ? const Err(ApiException('X', 'mất mạng')) : const Ok(0));
      final boom = await t.run<int>('Đo', (_) async => throw StateError('hỏng'));
      await Future<void>.delayed(Duration.zero);
      expect(outcomes.map((o) => (o.ok, o.message)), [
        (true, 'Đã tải lên 2 ảnh'),
        (false, 'Tải logo lỗi: mất mạng'),
        (false, 'Đo lỗi: Bad state: hỏng'),
      ]);
      expect(boom, isA<Err<int>>());
      outcomes[1].retry!();
      await Future<void>.delayed(Duration.zero);
      expect(calls, 2);
      expect(outcomes.last, isA<TaskOutcome>().having((o) => o.ok, 'ok', true));
      expect(t.isBusy, isFalse);
    });
  });

  group('AppShell (thanh trên cùng + báo kết quả)', () {
    late BackgroundTasks tasks;
    final key = GlobalKey<ScaffoldMessengerState>();

    Future<void> pump(WidgetTester t) => t.pumpWidget(
      MaterialApp(
        scaffoldMessengerKey: key,
        builder: (context, child) => AppShell(tasks: tasks, messengerKey: key, child: child!),
        home: const Scaffold(body: Center(child: Text('màn hình'))),
      ),
    );

    setUp(() => tasks = BackgroundTasks());

    testWidgets('ẩn khi rảnh; hiện liên tục khi chạy; theo % khi có; ẩn khi mọi tác vụ xong; báo xong', (t) async {
      await pump(t);
      expect(find.byType(LinearProgressIndicator), findsNothing);

      final a = Completer<Result<int>>(), b = Completer<Result<int>>();
      late ProgressCallback pa;
      unawaited(tasks.run('Tải 2 ảnh', (p) => (pa = p, a.future).$2, success: (n) => 'Đã tải lên $n ảnh'));
      await t.pump();
      expect(t.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, isNull);
      pa(0.5);
      await t.pump();
      expect(t.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, 0.5);

      unawaited(tasks.run('Đo', (_) => b.future, silent: true));
      a.complete(const Ok(2));
      await t.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget, reason: 'còn tác vụ Đo');
      expect(find.text('Đã tải lên 2 ảnh'), findsOneWidget);
      expect(find.text('màn hình'), findsOneWidget, reason: 'không chặn màn hình');

      b.complete(const Ok(0));
      await t.pumpAndSettle();
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('lỗi → SnackBar lỗi có nút Thử lại; bấm thì chạy lại', (t) async {
      await pump(t);
      var calls = 0;
      unawaited(
        tasks.run(
          'Tải logo',
          (_) async => ++calls == 1 ? const Err(ApiException('X', 'mất mạng')) : const Ok(1),
          success: (_) => 'Đã tải logo lên',
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Tải logo lỗi: mất mạng'), findsOneWidget);
      await t.tap(find.text('Thử lại'));
      await t.pumpAndSettle();
      expect(calls, 2);
      expect(find.text('Đã tải logo lên'), findsOneWidget);
    });
  });
}
