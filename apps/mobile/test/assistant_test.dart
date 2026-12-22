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

import 'helpers/fake_api.dart';
import 'helpers/ui.dart';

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
  bool finalized = false;
  final saved = <List<ProposalLine>>[];

  /// Cuộc chat cũ đã lưu ở gateway (lịch sử).
  List<Json> history = [];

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
    } else if (stage == 'gather' && (text?.contains('Trung bình') ?? false)) {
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
  Future<Result<List<Conversation>>> list(String projectId) async =>
      Ok([for (final h in history) Conversation.fromJson(h)]);

  @override
  Future<Result<Conversation>> get(String id) async =>
      Ok(Conversation.fromJson(history.firstWhere((h) => h['id'] == id, orElse: _conv)));

  @override
  Future<Result<Conversation>> setProposal(String id, List<ProposalLine> items) async {
    saved.add(items);
    return Ok(Conversation.fromJson(_conv()));
  }

  @override
  Future<Result<Conversation>> finalize(String id) async {
    finalized = true;
    return Ok(Conversation.fromJson({..._conv(), 'status': 'finalized'}));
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

Future<void> _openChat(WidgetTester t, _FakeRepo repo, void Function(List<ProposalLine>?) onResult) async {
  // Màn xem / sửa danh sách tải khu vực, công việc, nhóm vật liệu qua repository thật → API giả.
  await bootWithFakeApi({
    '/v1/projects/p1/catalog/works': (_) => {'items': <Object>[]},
    '/v1/catalog/categories': (_) => {'items': <Object>[]},
    '/v1/projects/p1/rooms': (_) => {'items': <Object>[]},
  }, signIn: false);
  await t.binding.setSurfaceSize(const Size(500, 1100));
  await t.pumpWidget(
    uiApp(
      Builder(
        builder: (ctx) => TextButton(
          onPressed: () async => onResult(
            await Navigator.of(ctx).push<List<ProposalLine>>(
              MaterialPageRoute(
                builder: (_) =>
                    AssistantChatScreen(projectId: 'p1', location: 'Cầu Giấy', repo: repo, tasks: BackgroundTasks()),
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
}

/// C6 [6]: chip đáp án trong câu hỏi của bộ khung chat AI.
Finder _chip(String label) => find.widgetWithText(FilterChip, label);

void main() {
  testWidgets('luồng app cũ: gợi ý đầu → AI hỏi → thẻ kết quả → Xem danh sách → Áp vào dự toán', (t) async {
    final repo = _FakeRepo();
    List<ProposalLine>? applied;
    await _openChat(t, repo, (v) => applied = v);
    expect(find.text('Bắt đầu nhanh'), findsOneWidget);
    expect(find.text('Cầu Giấy'), findsOneWidget, reason: 'dòng vị trí trên ô nhập');

    await t.tap(find.byKey(const Key('starter-Gợi ý cả nhà')));
    await t.pumpAndSettle();
    expect(repo.sent.single.$1, contains('Gợi ý vật liệu hoàn thiện'));
    expect(find.text('Phân khúc khách muốn?'), findsOneWidget);

    await t.tap(_chip('Trung bình'));
    await t.pump();
    await t.tap(find.byKey(const Key('answer-submit')));
    await t.pumpAndSettle();
    // Câu hỏi cũ không còn nút trả lời nhanh; thẻ kết quả mới nhất là "Bản hiện tại".
    expect(_chip('Tiết kiệm'), findsNothing);
    expect(find.text('Vật liệu đề xuất'), findsOneWidget);
    expect(find.text('1 vật liệu'), findsOneWidget);
    expect(find.text('Bản hiện tại'), findsOneWidget);
    expect(find.textContaining('Đã bỏ 1 gợi ý'), findsOneWidget);

    await t.tap(find.byKey(const Key('proposal-review')));
    await t.pumpAndSettle();
    expect(find.text('Xem & sửa vật liệu'), findsOneWidget);
    await t.tap(find.byKey(const Key('apply-estimate')));
    await t.pumpAndSettle();
    expect(applied!.single.material!.id, 'gach-lat-nen:abc');
    expect(repo.saved, isEmpty, reason: 'không sửa gì thì không lưu lại');
  });

  testWidgets('mở lại cuộc gần nhất của dự án (lịch sử), nút lịch sử → cuộc mới', (t) async {
    final repo = _FakeRepo()
      ..history = [
        {
          'id': 'old',
          'status': 'active',
          'stage': 'review',
          'createdAt': '2026-12-10T08:00:00Z',
          'proposal': [_line()],
          'messages': [
            {'id': 'u1', 'role': 'user', 'text': 'Lát sàn phòng khách'},
            {
              'id': 'b1',
              'role': 'assistant',
              'contents': [
                {'type': 'text', 'text': 'Đây là gợi ý cho phòng khách.'},
              ],
            },
          ],
        },
      ];
    await _openChat(t, repo, (_) {});
    expect(find.text('Lát sàn phòng khách'), findsWidgets, reason: 'tin cũ hiện lại + làm tiêu đề');
    expect(find.text('Đây là gợi ý cho phòng khách.'), findsOneWidget);

    await t.tap(find.byKey(const Key('chat-history')));
    await t.pumpAndSettle();
    expect(find.text('Lịch sử trò chuyện'), findsOneWidget);
    expect(find.byKey(const Key('history-old')), findsOneWidget);
    await t.tap(find.byKey(const Key('history-new')));
    await t.pumpAndSettle();
    expect(find.text('Bắt đầu nhanh'), findsOneWidget);
    expect(find.text('Cuộc trò chuyện mới'), findsOneWidget);
  });

  testWidgets('Xem danh sách → Tạo ảnh minh hoạ; rồi Chốt gửi khách → không chat tiếp', (t) async {
    final repo = _FakeRepo()
      ..stage = 'review'
      ..proposal = [_line()];
    repo.messages.add(
      repo._bot([
        {'type': 'materials', 'items': repo.proposal},
      ]),
    );
    repo.history = [repo._conv()];
    await _openChat(t, repo, (_) {});

    await t.tap(find.byKey(const Key('proposal-review')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('make-image')));
    await t.pumpAndSettle();
    expect(repo.imageAsked, isTrue);
    expect(find.byKey(const Key('generated-image')), findsOneWidget);
    expect(find.textContaining('ảnh tạm'), findsOneWidget);

    await t.tap(find.byKey(const Key('proposal-review')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('finalize')));
    await t.pumpAndSettle();
    await t.tap(find.text('Chốt'));
    await t.pumpAndSettle();
    expect(repo.finalized, isTrue);
    expect(find.text('Đã chốt gửi khách'), findsOneWidget);
    expect(find.byKey(const Key('ai-input')), findsNothing);
  });

  testWidgets(
    'màn sửa: đổi sang phương án thay thế / chọn sản phẩm khác / xoá / thêm → Lưu trả danh sách, dòng đổi = Thợ chọn',
    (t) async {
      final line = ProposalLine.fromJson(_line());
      ProposalEditorResult? saved;
      await t.binding.setSurfaceSize(const Size(900, 1600));
      await t.pumpWidget(
        uiApp(
          Builder(
            builder: (ctx) => TextButton(
              onPressed: () async => saved = await Navigator.of(ctx).push<ProposalEditorResult>(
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
      expect(t.widget<AppButton>(find.byKey(const Key('proposal-save'))).isButtonDisabled, isTrue);

      // Nhóm xổ xuống như app cũ: khu vực · bề mặt · công việc; ⋮ của dòng có Đổi sản phẩm / phương án AI / Xoá.
      expect(find.text('Phòng khách · Sàn · Lát nền'), findsOneWidget);
      await t.tap(find.byKey(Key('menu-${line.key}')));
      await t.pumpAndSettle();
      await t.tap(find.text('Đổi: Granite 80x80'));
      await t.pumpAndSettle();
      expect(find.text('Thợ chọn'), findsOneWidget);
      expect(find.text('Granite 80x80'), findsOneWidget);

      await t.tap(find.byKey(Key('menu-${line.key}')));
      await t.pumpAndSettle();
      await t.tap(find.text('Đổi sản phẩm'));
      await t.pumpAndSettle();
      expect(find.text('Gạch mới'), findsOneWidget);

      await t.tap(find.byKey(const Key('proposal-save')));
      await t.pumpAndSettle();
      expect(saved!.action, ProposalAction.save);
      expect(saved!.changed, isTrue);
      expect(saved!.lines.single.material!.id, 'gach-lat-nen:new');
      expect(saved!.lines.single.toJson(), containsPair('materialId', 'gach-lat-nen:new'));
    },
  );

  testWidgets('C5 [4]: chọn nhiều chip, chọn lại câu thường, nút tắt khi trống, gửi gộp', (t) async {
    final repo = _FakeRepo()
      ..history = [
        {
          'id': 'c_multi',
          'status': 'active',
          'stage': 'gather',
          'createdAt': '2026-12-18T08:00:00Z',
          'proposal': <Json>[],
          'messages': [
            {'id': 'u1', 'role': 'user', 'text': 'Xin chào'},
            {
              'id': 'b1',
              'role': 'assistant',
              'contents': [
                {'type': 'text', 'text': 'Anh/chị chọn giúp:'},
                {
                  'type': 'inquiry',
                  'questions': [
                    {
                      'id': 'style',
                      'text': 'Phong cách?',
                      'multi': true,
                      'options': ['Hiện đại', 'Tối giản', 'Vân gỗ'],
                    },
                    {
                      'id': 'budget',
                      'text': 'Phân khúc?',
                      'options': ['Tiết kiệm', 'Trung bình', 'Cao cấp'],
                    },
                  ],
                },
              ],
            },
          ],
        },
      ];
    await _openChat(t, repo, (_) {});

    expect(t.widget<FilledButton>(find.byKey(const Key('answer-submit'))).onPressed, isNull);
    expect(find.text('Gửi trả lời (0/2)'), findsOneWidget);

    // Mỗi lần chạm app vẽ lại (như người dùng thật) rồi mới chạm tiếp.
    for (final o in ['Hiện đại', 'Vân gỗ', 'Tiết kiệm', 'Cao cấp']) {
      await t.tap(_chip(o));
      await t.pump();
    }
    await t.pump();
    expect(t.widget<FilledButton>(find.byKey(const Key('answer-submit'))).onPressed, isNotNull);
    expect(find.text('Gửi trả lời (2/2)'), findsOneWidget);

    await t.tap(find.byKey(const Key('answer-submit')));
    await t.pumpAndSettle();
    expect(repo.sent.last.$1, 'Phong cách? Hiện đại, Vân gỗ\nPhân khúc? Cao cấp');
  });

  testWidgets('C5 [4]: Khác… gõ thêm và câu chưa chọn ghi (chưa trả lời)', (t) async {
    final repo = _FakeRepo()
      ..history = [
        {
          'id': 'c_other',
          'status': 'active',
          'stage': 'gather',
          'createdAt': '2026-12-18T08:00:00Z',
          'proposal': <Json>[],
          'messages': [
            {
              'id': 'b1',
              'role': 'assistant',
              'contents': [
                {
                  'type': 'inquiry',
                  'questions': [
                    {
                      'id': 'style',
                      'text': 'Phong cách?',
                      'multi': true,
                      'options': ['Hiện đại', 'Tối giản'],
                    },
                    {
                      'id': 'budget',
                      'text': 'Phân khúc?',
                      'options': ['Tiết kiệm', 'Trung bình'],
                    },
                  ],
                },
              ],
            },
          ],
        },
      ];
    await _openChat(t, repo, (_) {});

    // C6 [6]: "Khác…" gõ ở ô chat dưới cùng (ghi trả lời cho câu đó, chưa gửi).
    await t.tap(_chip('Khác…').first);
    await t.pump();
    expect(find.byKey(const Key('ai-answering')), findsOneWidget);
    expect(find.text('Trả lời: Phong cách?'), findsOneWidget);
    await t.enterText(find.byKey(const Key('ai-input')), 'vân đá xám');
    await t.pump();
    await t.tap(find.byKey(const Key('ai-send')));
    await t.pump();
    expect(repo.sent, isEmpty, reason: 'chỉ ghi trả lời, chưa gửi');
    expect(_chip('vân đá xám'), findsOneWidget, reason: 'chip Khác… hiện câu đã gõ');
    expect(find.text('Gửi trả lời (1/2)'), findsOneWidget);
    await t.tap(find.byKey(const Key('answer-submit')));
    await t.pumpAndSettle();
    expect(repo.sent.last.$1, 'Phong cách? vân đá xám\nPhân khúc? (chưa trả lời)');
  });

  testWidgets('C5 [4]: câu confirm_brief bấm là gửi ngay', (t) async {
    final repo = _FakeRepo()
      ..history = [
        {
          'id': 'c_brief',
          'status': 'active',
          'stage': 'gather',
          'createdAt': '2026-12-18T08:00:00Z',
          'proposal': <Json>[],
          'messages': [
            {
              'id': 'b1',
              'role': 'assistant',
              'contents': [
                {
                  'type': 'inquiry',
                  'questions': [
                    {
                      'id': 'confirm_brief',
                      'text': 'Yêu cầu như trên đúng chưa?',
                      'options': ['Đúng, gợi ý đi', 'Sửa lại'],
                    },
                  ],
                },
              ],
            },
          ],
        },
      ];
    await _openChat(t, repo, (_) {});
    expect(find.byKey(const Key('answer-submit')), findsNothing);
    await t.tap(_chip('Đúng, gợi ý đi'));
    await t.pumpAndSettle();
    expect(repo.sent.last.$1, 'Đúng, gợi ý đi');
  });
}
