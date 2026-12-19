import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';

import 'helpers/ui.dart';

void main() {
  testWidgets('E7 [5]: màu bong bóng theo người gửi', (t) async {
    await t.pumpWidget(uiApp(const Scaffold(body: Column(children: [
      ChatBubble(mine: true, child: Text('Gửi')),
      ChatBubble(mine: false, child: Text('Nhận')),
    ]))));
    final bubbles = find.byType(ChatBubble);
    for (final (i, color) in [ColorName.primary, ColorName.grayF3].indexed) {
      final container = t.widget<Container>(find.descendant(of: bubbles.at(i), matching: find.byType(Container)).first);
      expect((container.decoration! as BoxDecoration).color, color);
    }
  });

  testWidgets('E7 [5]: ô nhập ẩn nút đính kèm và tắt gửi khi trống', (t) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await t.pumpWidget(uiApp(Scaffold(body: ChatInputBar(controller: controller, busy: false, onSend: () {}))));
    expect(find.byKey(const Key('attach')), findsNothing);
    expect(t.widget<AppCircleButton>(find.byKey(const Key('send'))).onTap, isNull);
    expect(find.byKey(const Key('chat-input')), findsOneWidget);
  });

  test('E7 [5]: bốn dạng nhãn ngày', () {
    final now = DateTime(2026, 12, 19);
    expect(ChatDateDivider(now, now: now).label, 'Hôm nay');
    expect(ChatDateDivider(DateTime(2026, 12, 18), now: now).label, 'Hôm qua');
    expect(ChatDateDivider(DateTime(2026, 12, 16), now: now).label, 'Thứ Tư, 16/12');
    expect(ChatDateDivider(DateTime(2025, 12, 1), now: now).label, '01/12/2025');
  });

  testWidgets('E7 [5]: lưới một, hai và bảy ảnh', (t) async {
    for (final count in [1, 2, 7]) {
      await t.pumpWidget(uiApp(Scaffold(body: ChatImageGrid(
        images: List.filled(count, const ChatImageItem()), onTap: (_) {},
      ))));
      expect(find.byType(GestureDetector), findsWidgets);
      expect(find.text('+1'), count == 7 ? findsOneWidget : findsNothing);
    }
  });
}
