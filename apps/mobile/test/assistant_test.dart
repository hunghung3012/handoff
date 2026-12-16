import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/assistant/data/assistant_repository.dart';
import 'package:handoff_mobile/src/features/assistant/domain/assistant.dart';
import 'package:handoff_mobile/src/features/assistant/presentation/assistant_chat_screen.dart';
import 'package:handoff_mobile/src/features/assistant/presentation/proposal_editor_screen.dart';
import 'package:handoff_mobile/src/features/catalog/domain/material.dart';
import 'package:handoff_mobile/src/features/rooms/domain/room.dart';

Json _mat(String id, String name, {String rid = 'tile_floor', int price = 158000}) => {
  'id': id,
  'categoryId': 'gach-lat-nen',
  'name': name,
  'unit': 'm2',
  'unitPrice': price,
  'resourceId': rid,
  'selectable': true,
  'verified': true,
  'source': {'label': 'Công bố giá MẪU'},
};

Json _line({String mat = 'gach-lat-nen:abc', String name = 'Gạch vân đá 60x60', bool edited = false}) => {
  'roomId': 'r1',
  'room': 'Phòng khách',
  'surface': 'floor',
  'work': 'tile',
  'resourceId': 'tile_floor',
  'materialId': mat,
  'reason': 'Hợp phòng khách',
  'editedByUser': edited,
  'material': _mat(mat, name),
  'alternativeMaterials': [_mat('gach-lat-nen:xyz', 'Granite 80x80', price: 285000)],
};

/// Gateway giả: theo đúng luồng hỏi → gợi ý → xác nhận → hỏi ảnh → ảnh.
class _FakeRepo implements AssistantRepository {
  final sent = <(String?, String?)>[];
  var stage = 'gather';
  final messages = <Json>[];
  List<Json> proposal = [];
  bool imageAsked = false;

  Json _conv() => {'id': 'c1', 'status': 'active', 'stage': stage, 'messages': messages, 'proposal': proposal};
  Json _bot(List<Json> contents) => {'id': 'b${messages.length}', 'role': 'assistant', 'contents': contents};

  @override
  Future<Result<Conversation>> create(String projectId, {String? title}) async => Ok(Conversation.fromJson(_conv()));

  @override
  Future<Result<Conversation>> send(String id, {String? text, String? photoId, String? event}) async {
    sent.add((text, event));
    messages.add({'id': 'u${messages.length}', 'role': 'user', 'text': ?text, 'event': ?event});
    if (event == 'proposal_confirmed') {
      stage = 'offer_image';
      messages.add(
        _bot([
          {'type': 'text', 'text': 'Tạo ảnh minh hoạ?'},
          {
            'type': 'image_offer',
            'options': ['Có, tạo ảnh', 'Không cần'],
          },
        ]),
      );
    } else if (stage == 'gather' && text == 'Trung bình') {
      stage = 'review';
      proposal = [_line()];
      messages.add(
        _bot([
          {'type': 'text', 'text': 'Đề xuất'},
          {
            'type': 'materials',
            'items': proposal,
            'dropped': ['x'],
          },
        ]),
      );
    } else {
      messages.add(
        _bot([
          {'type': 'text', 'text': 'Phân khúc?'},
          {
            'type': 'inquiry',
            'questions': [
              {
                'id': 'budget',
                'text': 'Phân khúc khách muốn?',
                'options': ['Tiết kiệm', 'Trung bình'],
              },
            ],
          },
        ]),
      );
    }
    return Ok(Conversation.fromJson(_conv()));
  }

  @override
  Future<Result<Conversation>> image(String id) async {
    imageAsked = true;
    stage = 'done';
    messages.add(
      _bot([
        {
          'type': 'image',
          'caption': 'Ảnh minh hoạ tạm',
          'placeholder': true,
          'image': {'id': 'ph', 'thumbUrl': 'https://x/t.png', 'url': 'https://x/a.png'},
        },
      ]),
    );
    return Ok(Conversation.fromJson(_conv()));
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  testWidgets(
    'gợi ý đầu → AI hỏi (nút trả lời nhanh) → thẻ vật liệu → Danh sách ổn → Có, tạo ảnh → ảnh → Áp vào dự toán',
    (t) async {
      final repo = _FakeRepo();
      List<ProposalLine>? applied;
      await t.binding.setSurfaceSize(const Size(900, 1600));
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => TextButton(
              onPressed: () async => applied = await Navigator.of(ctx).push<List<ProposalLine>>(
                MaterialPageRoute(
                  builder: (_) => AssistantChatScreen(projectId: 'p1', repo: repo, tasks: BackgroundTasks()),
                ),
              ),
              child: const Text('mở'),
            ),
          ),
        ),
      );
      await t.tap(find.text('mở'));
      await t.pumpAndSettle();
      expect(find.text('Bắt đầu nhanh'), findsOneWidget);

      await t.tap(find.byKey(const Key('starter-Gợi ý cả nhà')));
      await t.pumpAndSettle();
      expect(repo.sent.single.$1, contains('Gợi ý vật liệu hoàn thiện'));
      expect(find.text('Phân khúc khách muốn?'), findsOneWidget);

      await t.tap(find.byKey(const Key('answer-budget-Trung bình')));
      await t.pumpAndSettle();
      expect(find.text('Vật liệu đề xuất'), findsOneWidget);
      expect(find.textContaining('Gạch vân đá 60x60'), findsOneWidget);
      expect(find.textContaining('Đã bỏ 1 gợi ý'), findsOneWidget);
      // Câu hỏi cũ không bấm lại được.
      expect(t.widget<ActionChip>(find.byKey(const Key('answer-budget-Tiết kiệm'))).onPressed, isNull);

      await t.tap(find.byKey(const Key('proposal-confirm')));
      await t.pumpAndSettle();
      expect(repo.sent.last.$2, 'proposal_confirmed');
      await t.tap(find.byKey(const Key('image-yes')));
      await t.pumpAndSettle();
      expect(repo.imageAsked, isTrue);
      expect(find.byKey(const Key('generated-image')), findsOneWidget);
      expect(find.textContaining('ảnh tạm'), findsOneWidget);

      await t.tap(find.byKey(const Key('apply-estimate')));
      await t.pumpAndSettle();
      expect(applied!.single.material!.id, 'gach-lat-nen:abc');
    },
  );

  testWidgets(
    'màn sửa: đổi sang phương án thay thế / chọn sản phẩm khác / xoá / thêm → Lưu trả danh sách, dòng đổi = Thợ chọn',
    (t) async {
      final line = ProposalLine.fromJson(_line());
      List<ProposalLine>? saved;
      await t.binding.setSurfaceSize(const Size(900, 1600));
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => TextButton(
              onPressed: () async => saved = await Navigator.of(ctx).push<List<ProposalLine>>(
                MaterialPageRoute(
                  builder: (_) => ProposalEditorScreen(
                    projectId: 'p1',
                    lines: [line],
                    refs: (
                      const [Room(id: 'r1', name: 'Phòng khách')],
                      {
                        'floor:tile': {
                          'surface': 'floor',
                          'work': 'tile',
                          'normName': 'Lát nền',
                          'materials': [
                            {'id': 'tile_floor'},
                          ],
                        },
                      },
                      {'tile_floor': 'Gạch lát nền'},
                    ),
                    pick: (_, rid, _) async => MaterialItem.fromJson(_mat('gach-lat-nen:new', 'Gạch mới', rid: rid)),
                  ),
                ),
              ),
              child: const Text('mở'),
            ),
          ),
        ),
      );
      await t.tap(find.text('mở'));
      await t.pumpAndSettle();
      expect(find.text('AI gợi ý'), findsOneWidget);
      expect(t.widget<TextButton>(find.byKey(const Key('proposal-save'))).onPressed, isNull);

      await t.tap(find.text('Đổi: Granite 80x80'));
      await t.pumpAndSettle();
      expect(find.text('Thợ chọn'), findsOneWidget);
      expect(find.text('Granite 80x80'), findsOneWidget);

      await t.tap(find.byKey(Key('change-${line.key}')));
      await t.pumpAndSettle();
      expect(find.text('Gạch mới'), findsOneWidget);

      await t.tap(find.byKey(const Key('proposal-save')));
      await t.pumpAndSettle();
      expect(saved!.single.material!.id, 'gach-lat-nen:new');
      expect(saved!.single.toJson(), containsPair('materialId', 'gach-lat-nen:new'));
    },
  );
}
