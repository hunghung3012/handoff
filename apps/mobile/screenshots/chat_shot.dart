import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/assistant/data/assistant_repository.dart';
import 'package:handoff_mobile/src/features/assistant/domain/assistant.dart';
import 'package:handoff_mobile/src/features/assistant/presentation/assistant_chat_screen.dart';
import 'package:handoff_mobile/src/features/catalog/domain/material.dart';

import 'shot.dart';

Json _mat(String id, String name, int price) => {
  'id': id,
  'categoryId': 'son',
  'name': name,
  'unit': 'lít',
  'unitPrice': price,
  'resourceId': 'paint',
  'selectable': true,
  'verified': true,
  'source': {'label': 'Công bố giá'},
};
Json _line(String room, String surface, String mat, String name) => {
  'roomId': room,
  'room': room,
  'surface': surface,
  'work': 'paint',
  'resourceId': 'paint',
  'materialId': mat,
  'material': _mat(mat, name, 270000),
};

final _conv = {
  'id': 'c1',
  'status': 'active',
  'stage': 'review',
  'createdAt': '2026-12-16T08:00:00Z',
  'proposal': [
    _line('Phòng ngủ', 'wall', 'a', 'Sơn nội thất cao cấp'),
    _line('Phòng ngủ', 'ceiling', 'b', 'Sơn trần chống ố'),
  ],
  'messages': [
    {'id': 'u1', 'role': 'user', 'text': 'Sơn lại phòng ngủ'},
    {
      'id': 'b1',
      'role': 'assistant',
      'contents': [
        {'type': 'text', 'text': 'Để gợi ý đúng loại sơn, anh/chị cho biết thêm:'},
        {
          'type': 'inquiry',
          'questions': [
            {'id': 'color', 'text': 'Màu chủ đạo khách muốn?', 'options': <String>[]},
            {'id': 'budget', 'text': 'Phân khúc: tiết kiệm, trung bình hay cao cấp?', 'options': <String>[]},
          ],
        },
      ],
    },
    {'id': 'u2', 'role': 'user', 'text': 'Màu trắng kem, trung bình'},
    {
      'id': 'b2',
      'role': 'assistant',
      'contents': [
        {
          'type': 'text',
          'text':
              'Dựa trên phòng ngủ 4×3 m đã đo và yêu cầu màu trắng kem phân khúc trung bình, đây là danh sách vật liệu đề xuất.',
        },
        {
          'type': 'materials',
          'items': [
            _line('Phòng ngủ', 'wall', 'a', 'Sơn nội thất cao cấp'),
            _line('Phòng ngủ', 'ceiling', 'b', 'Sơn trần chống ố'),
          ],
        },
      ],
    },
    {'id': 'u3', 'role': 'user', 'text': 'Có loại nào chống nấm mốc không?'},
    {
      'id': 'b3',
      'role': 'assistant',
      'contents': [
        {'type': 'text', 'text': 'Có. Tường phòng ngủ hướng tây dễ ẩm, anh/chị cân nhắc:'},
        {
          'type': 'inquiry',
          'questions': [
            {
              'id': 'mold',
              'text': 'Đổi sang sơn chống nấm mốc cho cả 4 bức tường?',
              'options': ['Đổi', 'Giữ nguyên'],
            },
          ],
        },
      ],
    },
  ],
};

class _Repo implements AssistantRepository {
  _Repo(this.items);
  final List<Json> items;
  @override
  Future<Result<List<Conversation>>> list(String projectId) async =>
      Ok([for (final c in items) Conversation.fromJson(c)]);
  @override
  noSuchMethod(Invocation i) => throw UnimplementedError();
}

void main() {
  testWidgets(
    'chat',
    (t) => shoot(
      t,
      '07-chat-ai',
      AssistantChatScreen(
        projectId: 'p1',
        location: 'Cầu Giấy, Hà Nội',
        repo: _Repo([_conv]),
        tasks: BackgroundTasks(),
      ),
    ),
  );
  testWidgets(
    'chat-trong',
    (t) => shoot(
      t,
      '08-chat-ai-trong',
      AssistantChatScreen(projectId: 'p1', location: 'Cầu Giấy, Hà Nội', repo: _Repo([]), tasks: BackgroundTasks()),
    ),
  );
}
