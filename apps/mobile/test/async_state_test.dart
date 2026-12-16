import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/core/network/api_exception.dart';
import 'package:handoff_mobile/src/core/result/result.dart';

/// Nguồn dữ liệu giả: mỗi lần gọi trả 1 Completer để test tự quyết lúc nào xong.
class _Source {
  final pending = <Completer<Result<List<String>>>>[];
  Future<Result<List<String>>> fetch() {
    final c = Completer<Result<List<String>>>();
    pending.add(c);
    return c.future;
  }

  void ok(List<String> v) => pending.removeAt(0).complete(Ok(v));
  void fail(String m) => pending.removeAt(0).complete(Err(ApiException('NETWORK', m)));
}

Widget _app(AsyncLoader<List<String>> l) => MaterialApp(
      home: Scaffold(
        body: AsyncView<List<String>>(
          loader: l,
          skeleton: const SkeletonList.tiles(count: 2),
          isEmpty: (v) => v.isEmpty,
          empty: const EmptyState(message: 'Chưa có dự án.'),
          builder: (_, v) => ListView(children: [for (final x in v) ListTile(title: Text(x))]),
        ),
      ),
    );

void main() {
  group('AsyncLoader', () {
    test('tải → dữ liệu; lỗi giữ dữ liệu cũ; lần gọi mới hơn thắng', () async {
      final s = _Source();
      final l = AsyncLoader<List<String>>(s.fetch);
      expect((l.value.hasData, l.value.loaded), (false, false));
      final f = l.load();
      expect(l.value.firstLoad, isTrue);
      s.ok(['A']);
      await f;
      expect(l.data, ['A']);
      expect((l.value.loaded, l.value.loading), (true, false));

      final f2 = l.load();
      expect(l.value.refreshing, isTrue, reason: 'có dữ liệu mà đang làm mới');
      s.fail('mất mạng');
      await f2;
      expect(l.data, ['A']);
      expect(l.value.error?.message, 'mất mạng');

      final older = l.load();
      final newer = l.load();
      s.ok(['cũ']);
      s.ok(['mới']);
      await Future.wait([older, newer]);
      expect(l.data, ['mới']);
    });

    test('cache: mở lại hiện ngay dữ liệu cũ rồi làm mới nền; xoá cache (sau khi ghi) thì tải lại từ đầu', () async {
      final cache = SwrCache();
      final s = _Source();
      final a = AsyncLoader<List<String>>(s.fetch, cacheKey: 'rooms:p1', cache: cache);
      final f = a.load();
      s.ok(['P1']);
      await f;

      final b = AsyncLoader<List<String>>(s.fetch, cacheKey: 'rooms:p1', cache: cache);
      expect(b.data, ['P1'], reason: 'có ngay, không chờ mạng');
      expect(b.value.loaded, isTrue);
      final g = b.load();
      expect(b.value.refreshing, isTrue);
      s.ok(['P1', 'P2']);
      await g;
      expect(cache.peek<List<String>>('rooms:p1'), ['P1', 'P2']);

      cache.clear();
      expect(AsyncLoader<List<String>>(s.fetch, cacheKey: 'rooms:p1', cache: cache).value.hasData, isFalse);
    });

    test('chạy qua BackgroundTasks (thanh trên cùng), không thông báo', () async {
      final tasks = BackgroundTasks();
      final outcomes = <TaskOutcome>[];
      tasks.outcomes.listen(outcomes.add);
      final s = _Source();
      final l = AsyncLoader<List<String>>(s.fetch, tasks: tasks);
      final f = l.load();
      expect(tasks.isBusy, isTrue);
      s.ok([]);
      await f;
      expect(tasks.isBusy, isFalse);
      expect(outcomes, isEmpty);
    });
  });

  group('AsyncView', () {
    testWidgets('tải nhanh: không nháy khung chờ; tải chậm: khung chờ sau 150 ms; "rỗng" CHỈ sau khi tải xong', (t) async {
      final s = _Source();
      final l = AsyncLoader<List<String>>(s.fetch);
      await t.pumpWidget(_app(l));
      unawaited(l.load());
      await t.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('skeleton')), findsNothing);
      expect(find.byKey(const Key('empty-state')), findsNothing);
      await t.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('skeleton')), findsOneWidget);
      expect(find.text('Chưa có dự án.'), findsNothing, reason: 'chưa tải xong thì không được nói rỗng');

      s.ok([]);
      await t.pump();
      await t.pump();
      expect(find.byKey(const Key('skeleton')), findsNothing);
      expect(find.text('Chưa có dự án.'), findsOneWidget);
    });

    testWidgets('lỗi lần đầu → thông điệp + Thử lại → có dữ liệu', (t) async {
      final s = _Source();
      final l = AsyncLoader<List<String>>(s.fetch);
      await t.pumpWidget(_app(l));
      unawaited(l.load());
      s.fail('Không kết nối được gateway');
      await t.pump();
      expect(find.byKey(const Key('error-state')), findsOneWidget);
      expect(find.text('Không kết nối được gateway'), findsOneWidget);
      await t.tap(find.text('Thử lại'));
      await t.pump();
      s.ok(['Nhà anh An']);
      await t.pump();
      await t.pump();
      expect(find.text('Nhà anh An'), findsOneWidget);
    });

    testWidgets('đã có dữ liệu mà làm mới: giữ nội dung, không khung chờ; làm mới lỗi → dải báo + giữ nội dung', (t) async {
      final s = _Source();
      final l = AsyncLoader<List<String>>(s.fetch);
      await t.pumpWidget(_app(l));
      unawaited(l.load());
      s.ok(['A']);
      await t.pump();
      await t.pump();

      unawaited(l.load());
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('A'), findsOneWidget);
      expect(find.byKey(const Key('skeleton')), findsNothing);
      s.fail('mất mạng');
      await t.pump();
      await t.pump();
      expect(find.text('A'), findsOneWidget);
      expect(find.byKey(const Key('error-banner')), findsOneWidget);
    });

    testWidgets('có cache: hiện ngay dữ liệu, không khung chờ', (t) async {
      final cache = SwrCache()..put('projects', ['Từ cache']);
      final s = _Source();
      final l = AsyncLoader<List<String>>(s.fetch, cacheKey: 'projects', cache: cache);
      await t.pumpWidget(_app(l));
      unawaited(l.load());
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Từ cache'), findsOneWidget);
      expect(find.byKey(const Key('skeleton')), findsNothing);
      s.ok(['Mới']);
      await t.pump();
      await t.pump();
      expect(find.text('Mới'), findsOneWidget);
    });
  });
}
