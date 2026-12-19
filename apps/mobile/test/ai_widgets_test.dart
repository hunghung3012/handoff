// C5 [5]: widget AI dùng chung (bước, suy nghĩ, chữ chạy, khung xương, chuyển cảnh) ở 360 px và 1400 px.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';

import 'helpers/ui.dart';

Future<void> pumpAt(WidgetTester t, double width, Widget child) async {
  t.view.physicalSize = Size(width, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    uiApp(
      Scaffold(
        body: SingleChildScrollView(padding: const EdgeInsets.all(16), child: child),
      ),
    ),
  );
  await t.pump(const Duration(milliseconds: 300));
}

const steps = [
  AiStep(key: 'read', text: 'Đang đọc yêu cầu', done: true),
  AiStep(key: 't1', text: 'Đang tra Gạch lát nền', done: true, detail: '12 mẫu'),
  AiStep(key: 't2', text: 'Đang tra Vữa', done: true, detail: '4 mẫu'),
  AiStep(key: 't3', text: 'Đang tra Gạch ốp tường', done: true, detail: '9 mẫu'),
  AiStep(key: 't4', text: 'Đang tra Sơn nội thất'),
];

void main() {
  for (final w in [360.0, 1400.0]) {
    testWidgets('dựng đủ widget ở $w px', (t) async {
      await pumpAt(
        t,
        w,
        const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AiProgressSteps(steps: steps),
            AiThinkingPanel(text: 'Phòng khách 24 m², cần gạch 60x60 vân đá sáng; WC cần chống trơn.'),
            AiStreamingText(text: 'Phòng khách dùng **gạch 60x60** vân đá'),
            AiSkeletonTable(action: true),
            AiSkeletonChoices(),
          ],
        ),
      );
      expect(t.takeException(), isNull);
      // 5 bước, hiện 4 gần nhất + "+1 bước"; bước đang chạy có vòng xoay.
      expect(find.text('+1 bước'), findsOneWidget);
      expect(find.byKey(const ValueKey('ai-step-read')), findsNothing);
      expect(find.text('Đang tra Sơn nội thất…'), findsOneWidget);
      expect(find.text('12 mẫu'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Đang suy nghĩ…'), findsOneWidget);
      expect(find.byKey(const Key('ai-skeleton-table')), findsOneWidget);
      expect(
        find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Đang lập danh sách vật liệu'),
        findsOneWidget,
      );
    });
  }

  testWidgets('khung suy nghĩ: thu gọn → mở xem hết → xong thì "Đã suy nghĩ N giây" và tự thu gọn', (t) async {
    final long = List.generate(30, (i) => 'Dòng suy nghĩ số $i.').join(' ');
    Widget panel(int? s) => AiThinkingPanel(text: long, seconds: s);
    await pumpAt(t, 400, panel(null));
    expect(find.byKey(const Key('ai-thinking-tail')), findsOneWidget);
    expect(find.byKey(const Key('ai-thinking-full')), findsNothing);
    await t.tap(find.byKey(const Key('ai-thinking-toggle')));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('ai-thinking-full')), findsOneWidget);
    expect(t.getSize(find.byKey(const Key('ai-thinking'))).height, lessThan(260));
    await t.pumpWidget(uiApp(Scaffold(body: panel(23))));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Đã suy nghĩ 23 giây'), findsOneWidget);
    expect(find.byKey(const Key('ai-thinking-full')), findsNothing);
    await t.tap(find.byKey(const Key('ai-thinking-toggle')));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('ai-thinking-full')), findsOneWidget);
  });

  testWidgets('không có chữ suy nghĩ thì không hiện khung', (t) async {
    await pumpAt(t, 400, const AiThinkingPanel(text: ''));
    expect(find.byKey(const Key('ai-thinking')), findsNothing);
  });

  testWidgets('khung xương bảng: đủ dòng và cột theo tham số', (t) async {
    await pumpAt(
      t,
      400,
      const AiSkeletonTable(rows: 6, columns: [0.2, 0.3, 0.15, 0.15], text: 'Đang dựng bảng vật liệu…'),
    );
    for (var r = 0; r < 6; r++) {
      expect(find.byKey(ValueKey('ai-skeleton-row-$r')), findsOneWidget);
    }
    // 4 cột + dòng phụ ở cột 2 = 5 khối / dòng.
    final row0 = find.byKey(const ValueKey('ai-skeleton-row-0'));
    expect(find.descendant(of: row0, matching: find.byType(Bone)), findsNWidgets(5));
    expect(find.textContaining('Đang dựng bảng vật liệu'), findsOneWidget);
  });

  testWidgets('chữ chạy: in đậm, con trỏ chỉ khi còn chạy', (t) async {
    expect(boldSpans('a **b** c').map((s) => (s.text, s.style?.fontWeight)).toList(), [
      ('a ', null),
      ('b', FontWeight.w700),
      (' c', null),
    ]);
    await pumpAt(t, 400, const AiStreamingText(text: 'Xin chào'));
    expect(find.textContaining('▍', findRichText: true), findsOneWidget);
    await pumpAt(t, 400, const AiStreamingText(text: 'Xin chào', streaming: false));
    expect(find.textContaining('▍', findRichText: true), findsNothing);
  });

  testWidgets('chuyển cảnh: khung xương → widget thật', (t) async {
    await pumpAt(t, 400, const AiPendingSwitcher(child: AiSkeletonTable(key: ValueKey('sk'))));
    expect(find.byKey(const Key('ai-skeleton-table')), findsOneWidget);
    await t.pumpWidget(
      uiApp(
        const Scaffold(
          body: AiPendingSwitcher(child: Text('Bảng thật', key: ValueKey('real'))),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Bảng thật'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('ai-skeleton-table')), findsNothing);
  });
}
