import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/core/network/api_exception.dart';
import 'package:handoff_mobile/src/core/result/result.dart';

/// Máy chủ giả: mỗi file 1 Completer; test tự đẩy % và kết thúc từng file. Huỷ → Err CANCELLED như ApiClient.
class _Server {
  final calls = <String, int>{};
  final progress = <String, void Function(double)>{};
  final done = <String, Completer<Result<String>>>{};

  Future<Result<String>> upload(UploadFile f, void Function(double) onProgress, CancelToken cancel) {
    calls[f.name] = (calls[f.name] ?? 0) + 1;
    progress[f.name] = onProgress;
    final c = done[f.name] = Completer<Result<String>>();
    cancel.whenCancel.then((_) {
      if (!c.isCompleted) c.complete(const Err(ApiException(ApiException.cancelled, 'Đã huỷ')));
    });
    return c.future;
  }

  void ok(String name) => done[name]!.complete(Ok('id-$name'));
  void fail(String name) => done[name]!.complete(const Err(ApiException('NETWORK', 'mất mạng')));
}

UploadFile _file(String name, int size) => UploadFile(name, Uint8List(size));

Future<void> _tick() => Future<void>.delayed(Duration.zero);

void main() {
  group('UploadController', () {
    test('tải song song, % tổng theo dung lượng, kết quả theo thứ tự chọn, thanh trên cùng theo %', () async {
      final s = _Server();
      final tasks = BackgroundTasks();
      final outcomes = <TaskOutcome>[];
      tasks.outcomes.listen(outcomes.add);
      final c = UploadController<String>(upload: s.upload, tasks: tasks);
      final run = c.start(
        [_file('a.jpg', 300), _file('b.heic', 100)],
        label: 'Tải 2 ảnh',
        success: (r) => 'Đã tải lên ${r.length} ảnh',
      );
      await _tick();
      expect(c.items.map((i) => i.status), [UploadStatus.uploading, UploadStatus.uploading]);
      s.progress['a.jpg']!(0.5);
      s.progress['b.heic']!(1.0);
      expect(c.progress, closeTo((300 * 0.5 + 100) / 400, 1e-9));
      expect(tasks.progress, closeTo(c.progress, 1e-9), reason: 'thanh trên cùng hiện % tổng');
      s.ok('b.heic');
      await _tick();
      expect(c.busy, isTrue);
      s.ok('a.jpg');
      final r = await run;
      expect(r, isA<Ok<List<String>>>().having((x) => x.value, 'value', ['id-a.jpg', 'id-b.heic']));
      expect(c.progress, 1.0);
      await _tick();
      expect(outcomes.single.message, 'Đã tải lên 2 ảnh');
      expect(tasks.isBusy, isFalse);
    });

    test('1 ảnh lỗi → Err + thông báo có Thử lại; thử lại đúng ảnh đó → đủ kết quả', () async {
      final s = _Server();
      final tasks = BackgroundTasks();
      final outcomes = <TaskOutcome>[];
      tasks.outcomes.listen(outcomes.add);
      final c = UploadController<String>(upload: s.upload, tasks: tasks);
      final run = c.start([_file('a', 10), _file('b', 10)], label: 'Tải 2 ảnh');
      await _tick();
      s.ok('a');
      s.fail('b');
      final r = await run;
      expect(r, isA<Err<List<String>>>());
      expect(c.items[1].status, UploadStatus.failed);
      expect(c.items[1].error, 'mất mạng');
      await _tick();
      expect(outcomes.single.ok, isFalse);
      expect(outcomes.single.message, contains('1/2 file lỗi: mất mạng'));
      expect(outcomes.single.retry, isNotNull);

      final again = c.retry(c.items[1].id, label: 'Tải lại ảnh');
      await _tick();
      expect(s.calls, {'a': 1, 'b': 2}, reason: 'chỉ tải lại ảnh lỗi');
      s.ok('b');
      expect((await again as Ok<List<String>>).value, ['id-a', 'id-b']);
    });

    test('Thử lại trên thông báo lỗi xếp lại mọi ảnh lỗi', () async {
      final s = _Server();
      final tasks = BackgroundTasks();
      final outcomes = <TaskOutcome>[];
      tasks.outcomes.listen(outcomes.add);
      final c = UploadController<String>(upload: s.upload, tasks: tasks, concurrency: 1);
      final run = c.start([_file('a', 10), _file('b', 10)], label: 'x');
      await _tick();
      s.fail('a');
      await _tick();
      s.fail('b');
      await run;
      await _tick();
      outcomes.last.retry!();
      await _tick();
      s.ok('a');
      await _tick();
      s.ok('b');
      await _tick();
      expect(c.items.every((i) => i.status == UploadStatus.done), isTrue);
    });

    test('huỷ 1 ảnh đang tải: ảnh đó "Đã huỷ", ảnh còn lại vẫn xong, kết quả bỏ ảnh huỷ', () async {
      final s = _Server();
      final c = UploadController<String>(upload: s.upload, tasks: BackgroundTasks());
      final run = c.start([_file('a', 10), _file('b', 10)], label: 'x');
      await _tick();
      c.cancel(c.items[0].id);
      s.ok('b');
      final r = await run;
      expect(c.items[0].status, UploadStatus.cancelled);
      expect((r as Ok<List<String>>).value, ['id-b']);
      expect(c.progress, 1.0, reason: 'ảnh huỷ không tính vào %');
    });
  });

  testWidgets('UploadProgressList: % từng ảnh, ✓ khi xong, Thử lại khi lỗi, dòng tổng', (t) async {
    final s = _Server();
    final c = UploadController<String>(upload: s.upload, tasks: BackgroundTasks());
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UploadProgressList<String>(controller: c, retryLabel: 'Tải lại'),
        ),
      ),
    );
    unawaited(c.start([_file('a.jpg', 100), _file('b.heic', 100)], label: 'x'));
    await t.pump();
    s.progress['a.jpg']!(0.42);
    await t.pump();
    expect(find.text('42%'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);
    expect(find.text('Đang tải 0/2 · 21%'), findsOneWidget);
    expect(find.text('Huỷ tất cả'), findsOneWidget);
    // Ảnh không giải mã được (bytes rỗng, như HEIC trên web) → hiện tên file.
    expect(find.text('b.heic'), findsOneWidget);

    s.ok('a.jpg');
    s.fail('b.heic');
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.text('Xong 1/2 · 1 ảnh lỗi'), findsOneWidget);
    await t.tap(find.text('Thử lại'));
    await t.pump();
    expect(s.calls['b.heic'], 2);
    s.ok('b.heic');
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.check_circle), findsNWidgets(2));
    expect(find.text('Đã tải xong 2/2'), findsOneWidget);
  });

  testWidgets('UploadProgressTile: gửi xong 100% chờ server → "Xử lý"; nút huỷ', (t) async {
    final s = _Server();
    final c = UploadController<String>(upload: s.upload, tasks: BackgroundTasks());
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UploadProgressList<String>(controller: c, retryLabel: 'x'),
        ),
      ),
    );
    unawaited(c.start([_file('a', 10)], label: 'x'));
    await t.pump();
    s.progress['a']!(1.0);
    await t.pump();
    expect(find.text('Xử lý'), findsOneWidget);
    await t.tap(find.byKey(Key('upload-cancel-${c.items.single.id}')));
    await t.pumpAndSettle();
    expect(find.text('Đã huỷ'), findsOneWidget);
  });
}
