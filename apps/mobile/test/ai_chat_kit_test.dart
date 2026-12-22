// C6 [4]: bộ khung AI ở điện thoại và màn rộng, không phụ thuộc hai màn nghiệp vụ.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/features/assistant/presentation/assistant_turn_controller.dart';

import 'helpers/fake_chat_realtime.dart';
import 'helpers/ui.dart';

/// C6 [4]: dùng theme thật và kích thước logic của thiết bị.
Future<void> pumpChat(WidgetTester t, double width, Widget widget) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 900);
  addTearDown(t.view.reset);
  await t.pumpWidget(uiApp(widget));
  await t.pump();
}

void main() {
  for (final width in [360.0, 1400.0]) {
    group('C6 [4] · $width px', () {
      testWidgets('header, tin hai bên, ghi chú, thẻ kết quả và đang gõ', (t) async {
        var opened = false;
        var reviewed = false;
        await pumpChat(
          t,
          width,
          AiChatScaffold(
            title: 'Nhập vật liệu qua AI',
            subtitle: 'Bảng giá đại lý tháng 12.xlsx',
            actions: [TextButton(onPressed: () => opened = true, child: const Text('Tài liệu (2)'))],
            body: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                const AiSystemNote(text: 'Kiểm tra bảng trước khi nhập.'),
                AiMessageBubble(text: 'Xem **bảng**', at: DateTime(2026, 12, 20, 9, 8)),
                AiMessageBubble(fromUser: true, text: 'Được', at: DateTime(2026, 12, 20, 9, 10)),
                AiResultCard(
                  title: 'Bảng đã sẵn sàng',
                  badge: const AppText('Mới'),
                  action: AppButton(title: 'Xem bảng & nhập', onPressed: () => reviewed = true),
                  child: const AppText('Có thể nhập 5/6 dòng'),
                ),
                const AiTypingIndicator(label: 'AI đang đọc bảng…'),
              ],
            ),
          ),
        );
        for (final text in [
          'Nhập vật liệu qua AI',
          'Bảng giá đại lý tháng 12.xlsx',
          'Kiểm tra bảng trước khi nhập.',
          '09:08',
          '09:10',
          'Bảng đã sẵn sàng',
          'Mới',
          'Có thể nhập 5/6 dòng',
          'AI đang đọc bảng…',
        ]) {
          expect(find.text(text), findsOneWidget);
        }
        expect(find.byType(ChatDotsTyping), findsOneWidget);
        expect(find.byIcon(Icons.auto_awesome), findsNWidgets(3));
        expect(t.widget<Icon>(find.byIcon(Icons.auto_awesome).first).color, ColorName.primary);
        final messages = find.byType(SelectableText);
        expect(messages, findsNWidgets(2));
        expect(t.widget<SelectableText>(messages.first).textSpan!.toPlainText(), 'Xem bảng');
        expect(t.getCenter(messages.first).dx, lessThan(t.getCenter(messages.last).dx));
        expect(t.widget<ChatBubble>(find.byType(ChatBubble).last).mine, isTrue);
        await t.tap(find.text('Tài liệu (2)'));
        await t.tap(find.widgetWithText(AppButton, 'Xem bảng & nhập'));
        expect((opened, reviewed), (true, true));
      });

      testWidgets('nguồn gạch chân mở đúng file, bảng và dòng kể cả khi câu hỏi đã cũ', (t) async {
        const ref = (fileId: 'file-2', tableIndex: 0, row: 32);
        AiSourceRef? tapped;
        await pumpChat(
          t,
          width,
          AiChatScaffold(
            title: 'AI',
            body: ListView(
              children: [
                AiMessageBubble(
                  children: [
                    for (final level in AiSeverity.values)
                      AiQuestionBlock(
                        text: level.name,
                        severity: level,
                        sourceRef: ref,
                        onSourceTap: (r) => tapped = r,
                      ),
                    AiQuestionBlock(text: 'Câu không có nguồn', onSourceTap: (r) => tapped = r),
                  ],
                ),
              ],
            ),
          ),
        );
        final colors = <Color?>{};
        for (final level in AiSeverity.values) {
          final style = t.widget<Text>(find.text(level.name)).style!;
          expect(style.decoration, TextDecoration.underline);
          colors.add(style.color);
        }
        expect(colors, hasLength(3));
        expect(t.widget<Text>(find.text('Câu không có nguồn')).style!.decoration, isNot(TextDecoration.underline));
        await t.tap(find.widgetWithText(InkWell, 'warning'));
        expect(tapped, ref);
        expect(find.byType(FilterChip), findsNothing);
      });

      for (final multi in [false, true]) {
        testWidgets('chọn, đổi, bỏ chọn (multi=$multi) và Khác… → composer → huỷ hoặc lưu', (t) async {
          final input = TextEditingController();
          final focus = FocusNode();
          addTearDown(input.dispose);
          addTearDown(focus.dispose);
          const question = 'Dòng 32 dùng loại gạch nào?';
          const options = ['Đá', 'Gạch', 'Một lựa chọn dài để kiểm tra xuống dòng trên màn hình hẹp'];
          var answers = <String>{};
          var other = false;
          String? sent;
          await pumpChat(
            t,
            width,
            StatefulBuilder(
              builder: (_, update) {
                void closeReply() {
                  input.clear();
                  update(() => other = false);
                }

                return AiChatScaffold(
                  title: 'Trợ lý AI',
                  body: ListView(
                    children: [
                      AiMessageBubble(
                        text: 'Cần xác nhận',
                        children: [
                          AiQuestionBlock(
                            text: question,
                            options: options,
                            multi: multi,
                            selected: answers,
                            onChanged: (value) => update(() => answers = value),
                            otherActive: other,
                            onOther: () {
                              input.text = answers.where((a) => !options.contains(a)).firstOrNull ?? '';
                              update(() => other = true);
                              focus.requestFocus();
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                  composer: AiComposer(
                    controller: input,
                    focusNode: focus,
                    answering: other ? question : null,
                    onCancelAnswer: closeReply,
                    onSend: (value) {
                      if (other) {
                        answers = {if (multi) ...answers.where(options.contains), if (value.isNotEmpty) value};
                        closeReply();
                      } else {
                        sent = value;
                      }
                    },
                  ),
                );
              },
            ),
          );
          Future<void> tap(String text) async {
            await t.tap(find.widgetWithText(FilterChip, text));
            await t.pumpAndSettle();
          }

          await tap('Đá');
          await tap('Gạch');
          expect(answers, {if (multi) 'Đá', 'Gạch'});
          expect(
            t.widgetList<FilterChip>(find.byType(FilterChip)).where((chip) => chip.selected),
            hasLength(multi ? 2 : 1),
          );
          await tap('Gạch');
          expect(answers, {if (multi) 'Đá'});
          await tap('Khác…');
          expect(focus.hasFocus, isTrue);
          expect(find.byType(TextField), findsOneWidget);
          expect(find.text('Trả lời: $question'), findsOneWidget);
          await t.enterText(find.byType(TextField), 'Bỏ');
          await t.tap(find.byTooltip('Huỷ'));
          await t.pumpAndSettle();
          expect(find.text('Trả lời: $question'), findsNothing);
          expect(input.text, isEmpty);
          await tap('Khác…');
          await t.enterText(find.byType(TextField), '  Gốm  ');
          await t.pump();
          await t.tap(find.byTooltip('Xong'));
          await t.pumpAndSettle();
          expect(answers, {if (multi) 'Đá', 'Gốm'});
          expect(find.text('Gốm'), findsOneWidget);
          expect(sent, isNull);
          await tap('Gốm');
          expect(input.text, 'Gốm');
          await t.enterText(find.byType(TextField), '');
          await t.tap(find.byTooltip('Xong'));
          await t.pumpAndSettle();
          expect(answers, {if (multi) 'Đá'});
          expect(find.text('Khác…'), findsOneWidget);
          await t.enterText(find.byType(TextField), '  Tin tự do ');
          await t.testTextInput.receiveAction(TextInputAction.send);
          expect(sent, 'Tin tự do');
        });
      }

      testWidgets('composer có slot, đính kèm, từng tiến độ, bỏ file và gửi', (t) async {
        final input = TextEditingController();
        addTearDown(input.dispose);
        var attached = false;
        var removed = false;
        String? sent;
        await pumpChat(
          t,
          width,
          AiChatScaffold(
            title: 'AI',
            body: const SizedBox.shrink(),
            composer: AiComposer(
              controller: input,
              leading: const Icon(Icons.location_on),
              trailing: const Icon(Icons.mic),
              onAttach: () => attached = true,
              onSend: (value) => sent = value,
              attachments: [
                AiAttachment(
                  name: 'Bảng giá tháng 11 nhà cung cấp A.xlsx',
                  progress: .35,
                  onRemove: () => removed = true,
                ),
                const AiAttachment(name: 'Sơn.pdf', progress: .8),
              ],
            ),
          ),
        );
        expect(find.byIcon(Icons.location_on), findsOneWidget);
        expect(find.byIcon(Icons.mic), findsOneWidget);
        final bars = find.byType(LinearProgressIndicator);
        expect(t.widgetList<LinearProgressIndicator>(bars).map((bar) => bar.value), [.35, .8]);
        expect(t.getBottomLeft(bars.first).dy, lessThan(t.getTopLeft(find.byType(TextField)).dy));
        await t.tap(find.byTooltip('Đính kèm'));
        await t.tap(find.byIcon(Icons.close));
        expect((attached, removed), (true, true));
        await t.enterText(find.byType(TextField), '   ');
        await t.pump();
        await t.tap(find.byTooltip('Gửi'));
        expect(sent, isNull);
        await t.enterText(find.byType(TextField), '  Xem bảng ');
        await t.pump();
        await t.tap(find.byTooltip('Gửi'));
        expect(sent, 'Xem bảng');
      });

      for (final key in ['conversationId', 'importId']) {
        testWidgets('$key: blocked bỏ ngay cả phần đã mở, giữ lời từ chối đến hết lượt', (t) async {
          final rt = FakeChatRealtime();
          final turn = AssistantTurnController(rt, idKey: key)
            ..attach()
            ..begin('id');
          addTearDown(turn.dispose);
          var seq = 0;
          final ids = {key: 'id', 'turnId': 't1'};
          void emit(Map<String, dynamic> event) =>
              rt.emit({...ids, 'type': 'assistant.progress', 'seq': ++seq, 'event': event});
          await pumpChat(
            t,
            width,
            AiChatScaffold(
              title: 'AI',
              body: ListView(children: [AiLiveTurn(turn: turn)]),
            ),
          );
          expect(find.byType(AiTypingIndicator), findsOneWidget);
          emit({'type': 'status', 'key': 'read', 'text': 'Đọc file'});
          emit({'type': 'thinking', 'delta': 'Suy nghĩ tạm'});
          emit({'type': 'text', 'delta': 'Chữ tạm'});
          emit({'type': 'pending', 'block': key == 'importId' ? 'import_table' : 'materials'});
          emit({'type': 'pending', 'block': 'inquiry'});
          await t.pump();
          await t.pump(const Duration(milliseconds: 300));
          final preview = [AiProgressSteps, AiThinkingPanel, AiStreamingText, AiSkeletonTable, AiSkeletonChoices];
          for (final type in preview) {
            expect(find.byType(type), findsOneWidget);
          }
          expect(t.widget<AiSkeletonTable>(find.byType(AiSkeletonTable)).action, key == 'conversationId');
          await t.tap(find.byKey(const Key('ai-thinking-toggle')));
          await t.pump();
          expect(find.text('Suy nghĩ tạm'), findsOneWidget);
          const refusal = 'Mình chỉ hỗ trợ về vật liệu.';
          emit({'type': 'blocked', 'message': refusal});
          await t.pump();
          expect(turn.blockedMessage, refusal);
          expect((turn.text, turn.thinking, turn.thinkingSeconds), ('', '', null));
          expect(turn.steps, isEmpty);
          expect(turn.pending, isEmpty);
          for (final type in preview) {
            expect(find.byType(type), findsNothing);
          }
          expect(find.text(refusal, findRichText: true), findsOneWidget);
          emit({'type': 'thinking', 'delta': 'Muộn'});
          emit({'type': 'text', 'delta': 'Muộn'});
          rt.emit({...ids, 'type': 'assistant.done'});
          await t.pump();
          expect((turn.done, turn.thinking, turn.text, turn.blockedMessage), (true, '', '', refusal));
          turn.end();
          await t.pump();
          expect(turn.blockedMessage, isNull);
          expect(find.byType(AiMessageBubble), findsNothing);
          turn.begin('id');
          await t.pump();
          expect(find.byType(AiTypingIndicator), findsOneWidget);
          emit({'type': 'blocked', 'message': ' '});
          await t.pump();
          expect(turn.blockedMessage, 'Yêu cầu này nằm ngoài phạm vi hỗ trợ.');
          turn.begin('id');
          expect(turn.blockedMessage, isNull);
        });
      }
    });
  }
}
