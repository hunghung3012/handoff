// C5 [5]: kiểm tra UI trên repository thật với gateway và socket giả.
import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/common/widgets/ai/chat/ai_before_after_card.dart';
import 'package:handoff_mobile/src/core/photos/project_photos_repository.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/assistant/data/assistant_repository.dart';
import 'package:handoff_mobile/src/features/assistant/presentation/assistant_chat_screen.dart';
import 'package:handoff_mobile/src/features/assistant/presentation/proposals_tab.dart';
import 'package:handoff_mobile/src/features/catalog/domain/material.dart';

import 'helpers/fake_api.dart';
import 'helpers/fake_chat_realtime.dart';
import 'helpers/ui.dart';

const _base = '/v1/assistant/conversations/c1';
const _changes = [
  {'target': 'floor', 'action': 'change', 'value': 'tông tối hơn', 'object': null},
  {'target': 'furniture', 'action': 'remove', 'object': 'ghế đỏ', 'value': null},
];
const _options = {
  'photoId': 'p2',
  'surfaces': ['floor'],
  'furniture': {
    'mode': 'keep_some',
    'keep': ['rèm'],
  },
};
Json _photo(String id) => {
  'id': id,
  'thumbUrl': 'https://test.invalid/$id.jpg',
  'url': 'https://test.invalid/full/$id.jpg',
};

Json _line(String surface, String name) => {
  'roomId': 'r1',
  'room': 'Phòng khách',
  'surface': surface,
  'work': 'tile',
  'resourceId': 'tile',
  'material': {
    'id': surface,
    'categoryId': 'tile',
    'name': name,
    'unit': 'm2',
    'unitPrice': 100000,
    'selectable': true,
  },
};

class _Photos implements ProjectPhotosRepository {
  String? uploaded;
  @override
  Future<Result<AttachedPhoto>> upload(
    String projectId, {
    required String kind,
    required List<int> bytes,
    required String filename,
    String? roomId,
    void Function(double)? onProgress,
    CancelToken? cancelToken,
  }) async {
    uploaded = '$projectId/$roomId/$kind/$filename';
    return Ok(AttachedPhoto.fromJson(_photo('p2')));
  }
}

/// C5 [5]: lưu tin nhắn như gateway và phát riêng trạng thái, không đưa URL vào sự kiện.
class _Chat {
  final rt = FakeChatRealtime();
  final photos = _Photos();
  final messages = <Json>[];
  final renders = <Object?>[];
  final edits = <Object?>[];
  Object? inspected;
  String stage = 'offer_image';
  bool empty = false;
  bool guest = false;
  int reads = 0;

  Json conv() => {
    'id': 'c1',
    'stage': stage,
    'status': guest ? 'finalized' : 'active',
    'proposal': [_line('floor', 'Gạch đá'), _line('wall', 'Sơn kem')],
    'messages': messages,
  };

  Json append(Json content) {
    messages.add({
      'id': 'm${messages.length}',
      'role': 'assistant',
      'contents': [content],
    });
    return conv();
  }

  Json setup({bool checked = false}) => append({
    'type': 'retexture_setup',
    'rooms': [
      {
        'roomId': 'r1',
        'name': 'Phòng khách',
        'surfaces': ['floor', 'wall'],
        'photos': empty && !checked ? <Json>[] : [_photo('p1'), _photo('p2')],
      },
    ],
    if (checked) ...{
      'photoId': 'p2',
      'inspect': {
        'isRoom': true,
        'furniture': ['ghế đỏ', 'rèm'],
        'visibleSurfaces': ['floor', 'wall'],
      },
    },
  });

  Json image(String status, {bool editing = false}) => {
    'type': 'image',
    'status': status,
    'sourceImage': _photo('p2'),
    'sourcePhotoId': 'p2',
    if (editing) ...{
      'changes': _changes,
      'baseImagePhotoId': 'after',
    } else ...{
      'surfaces': _options['surfaces'],
      'furniture': _options['furniture'],
    },
    if (status == 'done') ...{'image': _photo(editing ? 'edit' : 'after'), 'caption': 'Ảnh AI minh hoạ'},
    if (status == 'failed') 'error': 'Tạo ảnh quá thời gian chờ',
  };

  void finish(String status, {bool editing = false}) {
    if (status == 'done') stage = 'done';
    messages.last['contents'] = [image(status, editing: editing)];
    rt.emit({
      'type': 'assistant.progress',
      'scope': 'chat',
      'conversationId': 'c1',
      'turnId': messages.last['id'],
      'seq': 2,
      'event': {
        'type': 'status',
        'key': 'retexture',
        'status': status,
        'state': 'done',
        'messageId': messages.last['id'],
      },
    });
    rt.emit({'type': 'assistant.done', 'conversationId': 'c1', 'turnId': messages.last['id']});
  }

  Future<void> open(WidgetTester t, {Size size = const Size(430, 960), bool settle = true}) async {
    await t.binding.setSurfaceSize(size);
    addTearDown(() => t.binding.setSurfaceSize(null));
    final api = await bootWithFakeApi({
      'GET /v1/projects/project/assistant/conversations': (_) => {
        'items': [conv()],
      },
      'GET $_base': (_) {
        reads++;
        return conv();
      },
      'POST $_base/image': (_) => setup(),
      'POST $_base/retexture/inspect': (body) {
        inspected = body;
        return setup(checked: true);
      },
      'POST $_base/retexture': (body) {
        renders.add(body);
        return append(image('generating'));
      },
      'POST $_base/retexture/edit': (body) {
        edits.add(body);
        return append(image('generating', editing: true));
      },
      'POST $_base/messages': (body) {
        final text = (body as Json)['text'];
        messages.add({'id': 'u${messages.length}', 'role': 'user', 'text': text});
        if (text == 'vẽ mèo') {
          rt.emit({
            'type': 'assistant.progress',
            'turnId': 'out',
            'conversationId': 'c1',
            'seq': 1,
            'event': {'type': 'blocked', 'message': 'Chỉ hỗ trợ chỉnh phòng.'},
          });
          return append({'type': 'text', 'text': 'Chỉ hỗ trợ chỉnh phòng.'});
        }
        return append({'type': 'retexture_edit_confirm', 'changes': _changes, 'summary': 'Sàn tối hơn, bỏ ghế đỏ'});
      },
    }, signIn: false);
    final repo = AssistantRepository(api);
    await t.pumpWidget(
      uiApp(
        guest
            ? Scaffold(
                body: ProposalsTab(projectId: 'project', repo: repo, tasks: BackgroundTasks()),
              )
            : AssistantChatScreen(
                projectId: 'project',
                repo: repo,
                realtime: rt,
                tasks: BackgroundTasks(),
                photos: photos,
                pickImage: () async => ([1, 2, 3], 'phong.jpg'),
              ),
      ),
    );
    // Thẻ đang vẽ có hiệu ứng lấp lánh chạy mãi: không chờ settle.
    settle ? await t.pumpAndSettle() : await t.pump(const Duration(milliseconds: 500));
  }
}

Future<void> _tap(WidgetTester t, Finder target, {bool pending = false}) async {
  await t.ensureVisible(target);
  await t.pump();
  await t.tap(target);
  await t.pump();
  if (pending) {
    await t.pump(const Duration(milliseconds: 400));
  } else {
    await t.pumpAndSettle();
  }
}

Future<void> _send(WidgetTester t, String text) async {
  await t.enterText(find.byKey(const Key('ai-input')), text);
  await t.pump();
  await _tap(t, find.byKey(const Key('ai-send')));
}

void main() {
  testWidgets('C5 [5] chọn ảnh, inspect, chọn nhiều, xác nhận, nhận ảnh qua socket, kéo và mở toàn màn hình', (
    t,
  ) async {
    final c = _Chat();
    c.append({
      'type': 'image_offer',
      'options': ['Có, tạo ảnh', 'Không cần'],
    });
    await c.open(t);
    await _tap(t, find.byKey(const Key('image-yes')));
    await _tap(t, find.byKey(const Key('pick-p2')));
    expect(c.inspected, {'photoId': 'p2'});
    expect(t.widget<FilterChip>(find.widgetWithText(FilterChip, 'Sàn · Gạch đá')).selected, isTrue);
    await _tap(t, find.widgetWithText(FilterChip, 'Tường · Sơn kem'));
    await _tap(t, find.widgetWithText(FilterChip, 'Giữ một số'));
    expect(t.widget<FilledButton>(find.byKey(const Key('review-room'))).onPressed, isNull);
    await _tap(t, find.widgetWithText(FilterChip, 'rèm'));
    await _tap(t, find.byKey(const Key('review-room')));
    expect(find.textContaining('Phòng khách · Ảnh 2'), findsOneWidget);
    expect(find.text('Giữ lại rèm'), findsOneWidget);
    expect(c.renders, isEmpty);
    await _tap(t, find.text('Đổi tuỳ chọn'));
    await _tap(t, find.byKey(const Key('review-room')));
    await _tap(t, find.byKey(const Key('render-room')), pending: true);
    expect(c.renders.single, _options);
    expect(find.text('Đang vẽ lại phòng…'), findsOneWidget);
    c.rt.emit({'type': 'assistant.done', 'conversationId': 'other', 'turnId': c.messages.last['id']});
    await t.pump();
    expect(c.reads, 0);
    c.finish('done');
    await t.pumpAndSettle();
    expect(c.reads, 1);
    expect(find.text('Áp vào dự toán'), findsOneWidget);
    expect(find.text('Chốt gửi khách'), findsOneWidget);
    final slider = find.byKey(const Key('compare-slider'));
    final grip = find.byIcon(Icons.swap_horiz_rounded);
    final x = t.getCenter(grip).dx;
    await t.drag(slider, const Offset(100, 0));
    await t.pumpAndSettle();
    expect(t.getCenter(grip).dx, greaterThan(x));
    await _tap(t, slider);
    expect(find.byKey(const Key('compare-fullscreen')), findsOneWidget);
    await t.tap(find.byType(CloseButton));
    await t.pumpAndSettle();
    await _tap(t, find.text('Vẽ lại'), pending: true);
    expect(c.renders, [_options, _options]);
    c.finish('failed');
    await t.pumpAndSettle();
    expect(find.text('Tạo ảnh quá thời gian chờ'), findsOneWidget);
    await _tap(t, find.text('Thử lại'), pending: true);
    expect(c.renders.last, _options);
    expect(c.renders.length, 3);
    c.finish('done');
    await t.pumpAndSettle();
    await _tap(t, find.text('Đổi tuỳ chọn'));
    expect(find.byKey(const Key('pick-p2')), findsOneWidget);
  });

  testWidgets('C5 [5] mất socket lúc đang vẽ → 15 giây tự lấy lại hội thoại, ảnh hiện, rồi thôi hỏi', (t) async {
    final c = _Chat()..setup(checked: true);
    c.append(c.image('generating'));
    await c.open(t, settle: false);
    expect(find.text('Đang vẽ lại phòng…'), findsOneWidget);
    final before = c.reads;
    // Gateway vẽ xong nhưng sự kiện socket bị mất: không emit.
    c.stage = 'done';
    c.messages.last['contents'] = [c.image('done')];
    await t.pump(const Duration(seconds: 16));
    await t.pumpAndSettle();
    expect(c.reads, before + 1);
    expect(find.text('Đang vẽ lại phòng…'), findsNothing);
    expect(find.byKey(const Key('compare-slider')), findsOneWidget);
    await t.pump(const Duration(seconds: 40));
    expect(c.reads, before + 1, reason: 'hết tin generating thì không hỏi nữa');
  });

  testWidgets('C5 [5] phòng chưa có ảnh → tải survey gắn roomId → inspect', (t) async {
    final c = _Chat()..empty = true;
    c.setup();
    await c.open(t, size: const Size(330, 710));
    await _tap(t, find.byKey(const Key('upload-r1')));
    expect(c.photos.uploaded, 'project/r1/survey/phong.jpg');
    expect(c.inspected, {'photoId': 'p2'});
    expect(find.text('Đổi bề mặt nào?'), findsOneWidget);
  });

  testWidgets('C5 [5] thợ gõ → huỷ hoặc xác nhận đúng changes, lỗi chỉnh thử lại, ngoài phạm vi chỉ từ chối', (
    t,
  ) async {
    final c = _Chat()..stage = 'done';
    c.append(c.image('done'));
    await c.open(t);
    expect(
      t.widget<TextField>(find.byKey(const Key('ai-input'))).decoration?.hintText,
      'Muốn chỉnh gì trên ảnh? vd. sàn tối màu hơn, bỏ cái ghế',
    );
    await _send(t, 'Sàn tối hơn');
    expect(find.text('Sàn tối hơn, bỏ ghế đỏ'), findsOneWidget);
    await _tap(t, find.text('Huỷ'));
    expect(c.edits, isEmpty);
    expect(find.text('Chỉnh ảnh'), findsNothing);
    await _send(t, 'Cho sàn tối màu hơn và bỏ cái ghế đỏ');
    await _tap(t, find.byKey(const Key('confirm-room-edit')), pending: true);
    expect(c.edits.single, {'changes': _changes});
    expect(find.text('Đang chỉnh ảnh…'), findsOneWidget);
    c.finish('failed', editing: true);
    await t.pumpAndSettle();
    await _tap(t, find.text('Thử lại'), pending: true);
    expect(c.edits, [
      {'changes': _changes},
      {'changes': _changes},
    ]);
    c.finish('done', editing: true);
    await t.pumpAndSettle();
    await _send(t, 'vẽ mèo');
    expect(find.text('Chỉ hỗ trợ chỉnh phòng.'), findsOneWidget);
    expect(find.text('Chỉnh ảnh'), findsNothing);
    expect(c.edits.length, 2);
    expect(c.renders, isEmpty);
  });

  testWidgets('C5 [5] khách xem trước / sau không có nút vẽ hoặc sửa', (t) async {
    final c = _Chat()
      ..guest = true
      ..stage = 'done';
    c.append(c.image('done'));
    c.append(c.image('failed'));
    await c.open(t);
    expect(find.byType(AiBeforeAfterCard), findsOneWidget);
    expect(find.text('Trước'), findsOneWidget);
    expect(find.text('Sau'), findsOneWidget);
    expect(find.text('Vẽ lại'), findsNothing);
    expect(find.text('Đổi tuỳ chọn'), findsNothing);
    expect(find.text('Thử lại'), findsNothing);
    expect(find.byKey(const Key('ai-input')), findsNothing);
  });
}
