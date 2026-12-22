// C5 [6]: lượt trợ lý chạy dần qua WebSocket: controller dựng trạng thái từ sự kiện; màn chat hiện bước / suy nghĩ /
// chữ / khung xương rồi thay bằng câu trả lời thật; không có sự kiện thì vẫn 3 chấm cũ.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/assistant/data/assistant_repository.dart';
import 'package:handoff_mobile/src/features/assistant/domain/assistant.dart';
import 'package:handoff_mobile/src/features/assistant/presentation/assistant_chat_screen.dart';
import 'package:handoff_mobile/src/features/assistant/presentation/assistant_turn_controller.dart';
import 'package:handoff_mobile/src/features/catalog/data/catalog_repository.dart';
import 'package:handoff_mobile/src/features/catalog/domain/material.dart';
import 'package:handoff_mobile/src/features/catalog/domain/material_import.dart';
import 'package:handoff_mobile/src/features/catalog/presentation/import/ai_import_screen.dart';

import 'helpers/fake_api.dart';
import 'helpers/fake_chat_realtime.dart';
import 'helpers/ui.dart';

Map<String, dynamic> progress(int seq, Map<String, dynamic> event, {String conv = 'c1', String turn = 't1'}) => {
  'type': 'assistant.progress',
  'conversationId': conv,
  'turnId': turn,
  'seq': seq,
  'event': event,
};

Map<String, dynamic> doneEv({String conv = 'c1', String turn = 't1'}) => {
  'type': 'assistant.done',
  'conversationId': conv,
  'turnId': turn,
};

final _line = {
  'roomId': 'r1',
  'room': 'Phòng khách',
  'surface': 'floor',
  'work': 'tile',
  'resourceId': 'tile_floor',
  'materialId': 'gach-lat-nen:abc',
  'material': {
    'id': 'gach-lat-nen:abc',
    'categoryId': 'gach-lat-nen',
    'name': 'Gạch vân đá 60x60',
    'unit': 'm2',
    'unitPrice': 158000,
    'resourceId': 'tile_floor',
    'selectable': true,
  },
};

/// Gateway giả: `send` chờ tới khi test gọi [reply].
class _SlowRepo implements AssistantRepository {
  final _wait = <Completer<void>>[];
  Json conv = {'id': 'c1', 'status': 'active', 'stage': 'gather', 'messages': <Json>[], 'proposal': <Json>[]};

  void reply() => _wait.removeAt(0).complete();

  @override
  Future<Result<Conversation>> create(String projectId, {String? title}) async => Ok(Conversation.fromJson(conv));

  @override
  Future<Result<List<Conversation>>> list(String projectId) async => const Ok([]);

  @override
  Future<Result<Conversation>> send(String id, {String? text, String? photoId, String? event}) async {
    final c = Completer<void>();
    _wait.add(c);
    await c.future;
    conv = {
      ...conv,
      'stage': 'review',
      'proposal': [_line],
      'messages': [
        {'id': 'u1', 'role': 'user', 'text': text},
        {
          'id': 'b1',
          'role': 'assistant',
          'contents': [
            {'type': 'text', 'text': 'Đề xuất gạch vân đá'},
            {
              'type': 'materials',
              'items': [_line],
              'dropped': <String>[],
            },
          ],
        },
      ],
    };
    return Ok(Conversation.fromJson(conv));
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// Nhập vật liệu: `sendImportMessage` chờ tới khi test gọi [reply] (C6 [5]: phiên tạo trước, lượt AI chạy khi gửi tin).
class _SlowImportRepo implements CatalogRepository {
  final _wait = Completer<void>();
  void reply() => _wait.complete();

  @override
  Future<Result<ImportSession>> sendImportMessage(String id, String text) async {
    await _wait.future;
    return Ok(ImportSession(
      id: 'i1', mode: 'ai', filename: '', committed: false, ready: false, rows: const [], errors: const [],
      messages: [
        ImportMessage(fromUser: true, text: text, at: DateTime(2026, 12, 20)),
        ImportMessage(fromUser: false, text: 'Đã ghép 1 bảng.', at: DateTime(2026, 12, 20)),
      ],
      total: 0, okCount: 0, hasSource: false,
    ));
  }

  @override
  Future<Result<List<ImportSessionSummary>>> aiImports({String? status}) async => const Ok([]);

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  group('AssistantTurnController', () {
    test('dựng bước / suy nghĩ / chữ / khối; bỏ hội thoại khác, lượt khác, seq cũ', () async {
      final rt = FakeChatRealtime();
      var now = DateTime(2026, 12, 20, 10);
      final c = AssistantTurnController(rt, now: () => now)..attach();
      expect(rt.starts, 1);
      rt.emit(progress(1, {'type': 'text', 'delta': 'x'})); // chưa begin → bỏ
      await Future<void>.delayed(Duration.zero);
      c.begin('c1');
      rt
        ..emit(progress(1, {'type': 'status', 'key': 'read', 'text': 'Đang đọc yêu cầu', 'state': 'running'}))
        ..emit(progress(1, {'type': 'text', 'delta': 'trùng seq'}))
        ..emit(progress(5, {'type': 'text', 'delta': 'hội thoại khác'}, conv: 'c2'))
        ..emit(progress(2, {'type': 'thinking', 'delta': 'Cần '}))
        ..emit(progress(3, {'type': 'thinking', 'delta': 'tra gạch.'}))
        ..emit(progress(9, {'type': 'text', 'delta': 'lượt khác'}, turn: 't0'))
        ..emit(progress(4, {'type': 'status', 'key': 'read', 'text': 'Đang đọc yêu cầu', 'state': 'done'}))
        ..emit(
          progress(5, {'type': 'status', 'key': 't1', 'text': 'Đang tra Gạch lát nền', 'state': 'done', 'detail': '2 mẫu'}),
        );
      await Future<void>.delayed(Duration.zero);
      expect(c.hasEvents, isTrue);
      expect(c.steps.map((s) => (s.key, s.done, s.detail)), [('read', true, null), ('t1', true, '2 mẫu')]);
      expect(c.thinking, 'Cần tra gạch.');
      expect(c.thinkingSeconds, isNull);
      now = now.add(const Duration(seconds: 23));
      rt
        ..emit(progress(6, {'type': 'text', 'delta': 'Phòng khách '}))
        ..emit(progress(7, {'type': 'text', 'delta': 'dùng gạch'}))
        ..emit(progress(8, {'type': 'pending', 'block': 'materials', 'text': '…'}));
      await Future<void>.delayed(Duration.zero);
      expect(c.thinkingSeconds, 23);
      expect(c.text, 'Phòng khách dùng gạch');
      expect(c.pending, {'materials'});
      expect(c.done, isFalse);
      rt.emit(doneEv());
      await Future<void>.delayed(Duration.zero);
      expect(c.done, isTrue);
      c.end();
      expect((c.active, c.hasEvents, c.text, c.steps.length), (false, false, '', 0));
      c.dispose();
    });

    test('importId cho nhập vật liệu', () async {
      final rt = FakeChatRealtime();
      final c = AssistantTurnController(rt, idKey: 'importId')..attach();
      c.begin('i1');
      rt.emit({
        'type': 'assistant.progress',
        'importId': 'i1',
        'turnId': 't',
        'seq': 1,
        'event': {'type': 'pending', 'block': 'import_table'},
      });
      await Future<void>.delayed(Duration.zero);
      expect(c.pending, {'import_table'});
      c.dispose();
    });
  });

  group('màn chat trợ lý', () {
    Future<(_SlowRepo, FakeChatRealtime)> open(WidgetTester t) async {
      await bootWithFakeApi({}, signIn: false);
      await t.binding.setSurfaceSize(const Size(500, 1100));
      final repo = _SlowRepo();
      final rt = FakeChatRealtime();
      await t.pumpWidget(uiApp(AssistantChatScreen(projectId: 'p1', repo: repo, tasks: BackgroundTasks(), realtime: rt)));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('ai-input')), 'Phòng khách lát gạch vân đá');
      await t.pump();
      await t.tap(find.byKey(const Key('ai-send')));
      await t.pump();
      return (repo, rt);
    }

    testWidgets('sự kiện → bước + suy nghĩ + chữ + khung xương; response về → thẻ thật thay khung xương', (t) async {
      final (repo, rt) = await open(t);
      // Chưa có sự kiện: 3 chấm như cũ.
      expect(find.byKey(const Key('typing')), findsOneWidget);
      rt
        ..emit(progress(1, {'type': 'status', 'key': 'read', 'text': 'Đang đọc yêu cầu', 'state': 'done'}))
        ..emit(progress(2, {'type': 'status', 'key': 't1', 'text': 'Đang tra Gạch lát nền', 'state': 'running'}))
        ..emit(progress(3, {'type': 'thinking', 'delta': 'Cần gạch 60x60.'}))
        ..emit(progress(4, {'type': 'text', 'delta': 'Đề xuất **gạch**'}))
        ..emit(progress(5, {'type': 'pending', 'block': 'materials', 'text': 'Đang lập danh sách vật liệu…'}));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('typing')), findsNothing);
      expect(find.text('Đang tra Gạch lát nền…'), findsOneWidget);
      expect(find.byKey(const Key('ai-thinking')), findsOneWidget);
      expect(find.textContaining('Đề xuất', findRichText: true), findsWidgets);
      expect(find.byKey(const Key('ai-skeleton-table')), findsOneWidget);
      // Ô nhập vẫn khoá khi đang chờ.
      expect(find.byKey(const Key('result-current')), findsNothing);

      repo.reply();
      rt.emit(doneEv());
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('result-current')), findsOneWidget);
      expect(find.byKey(const Key('ai-skeleton-table')), findsNothing);
      expect(find.byKey(const Key('ai-steps')), findsNothing);
      await t.pumpAndSettle();
    });

    testWidgets('C6 [6]: bị chặn ngoài phạm vi giữa chừng: chữ đã hiện biến mất, chỉ còn lời từ chối', (t) async {
      final (repo, rt) = await open(t);
      rt.emit(progress(1, {'type': 'text', 'delta': 'Bài thơ mùa xuân'}));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('Bài thơ', findRichText: true), findsWidgets);
      rt.emit(progress(2, {'type': 'blocked', 'message': 'Mình chỉ hỗ trợ gợi ý vật liệu cho dự án.'}));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('Bài thơ', findRichText: true), findsNothing);
      expect(find.textContaining('Mình chỉ hỗ trợ', findRichText: true), findsOneWidget);
      repo.reply();
      rt.emit(doneEv());
      await t.pumpAndSettle();
    });

    testWidgets('không có WebSocket / không có sự kiện: 3 chấm cũ rồi câu trả lời', (t) async {
      final (repo, rt) = await open(t);
      await t.pump(const Duration(seconds: 2));
      expect(find.byKey(const Key('typing')), findsOneWidget);
      // Sự kiện của hội thoại khác không làm đổi gì.
      rt.emit(progress(1, {'type': 'text', 'delta': 'khác'}, conv: 'c9'));
      await t.pump();
      expect(find.byKey(const Key('typing')), findsOneWidget);
      repo.reply();
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('typing')), findsNothing);
      expect(find.byKey(const Key('result-current')), findsOneWidget);
      await t.pumpAndSettle();
    });
  });

  testWidgets('C5 [8] / C6 [5]: nhập vật liệu qua AI: lượt chạy hiện bước + khung xương bảng, rồi tin thật', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1000));
    final repo = _SlowImportRepo();
    final rt = FakeChatRealtime();
    const tile = MaterialCategory(id: 'gach-lat-nen', name: 'Gạch lát nền', unit: 'm2', resourceId: 'tile_floor');
    await t.pumpWidget(uiApp(AiImportScreen(repo: repo, categories: const [tile], session: ImportSession.empty('i1'), realtime: rt)));
    await t.pump();
    // Panel tải mở sẵn; đóng để danh sách tin đủ chỗ.
    await t.tap(find.byTooltip('Đóng bảng tải'));
    await t.pump();
    await t.enterText(find.byKey(const Key('ai-input')), 'ghép cột giúp');
    await t.pump();
    await t.tap(find.byKey(const Key('ai-send')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('AI đang trả lời…', skipOffstage: false), findsOneWidget);
    Map<String, dynamic> ev(int seq, Map<String, dynamic> e) =>
        {'type': 'assistant.progress', 'scope': 'import', 'importId': 'i1', 'turnId': 't', 'seq': seq, 'event': e};
    rt
      ..emit(ev(1, {'type': 'status', 'key': 'read', 'text': 'Đang đọc file', 'state': 'running'}))
      ..emit(ev(2, {'type': 'pending', 'block': 'import_table', 'text': 'Đang dựng bảng vật liệu…'}))
      ..emit({'type': 'assistant.progress', 'conversationId': 'c1', 'turnId': 'x', 'seq': 9, 'event': {'type': 'text', 'delta': 'chat'}});
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Đang đọc file…'), findsOneWidget);
    expect(find.byKey(const Key('ai-skeleton-table')), findsOneWidget);
    expect(find.textContaining('chat', findRichText: true), findsNothing);
    repo.reply();
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('ai-skeleton-table')), findsNothing);
    expect(find.text('Đã ghép 1 bảng.'), findsOneWidget);
    await t.pumpAndSettle();
  });
}
