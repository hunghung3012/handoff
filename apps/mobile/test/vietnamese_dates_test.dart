import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/features/quotes/presentation/quote_detail_screen.dart';

import 'helpers/fake_api.dart';
import 'helpers/samples.dart';
import 'helpers/ui.dart';

Future<void> _openQuote(WidgetTester t, String status) async {
  t.view.physicalSize = const Size(360, 640) * t.view.devicePixelRatio;
  addTearDown(t.view.resetPhysicalSize);
  t.platformDispatcher.textScaleFactorTestValue = 1.3;
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  t.platformDispatcher.localeTestValue = const Locale('en', 'US');
  addTearDown(t.platformDispatcher.clearLocaleTestValue);

  await bootWithFakeApi({}, signIn: false);
  final quote = sampleQuote(status: status, terms: {'startDate': '2026-12-21'});
  await t.pumpWidget(uiApp(QuoteDetailScreen(quote: quote, isContractor: true)));
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, String key) async {
  final target = find.byKey(Key(key));
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void _expectVietnameseCalendar(WidgetTester t) {
  final calendar = find.byType(CalendarDatePicker);
  final date = t.widget<CalendarDatePicker>(calendar).initialDate!;
  final month = find.textContaining(RegExp('tháng ${date.month}\\b', caseSensitive: false));
  expect(find.descendant(of: calendar, matching: month), findsOneWidget);
  expect(find.textContaining(RegExp(r'^H(uỷ|ủy)$')), findsOneWidget);

  // Kiểm tra thứ tự các cột thực tế trên màn hình.
  var previous = t.getTopLeft(calendar).dx;
  for (final day in ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN']) {
    final column = t.getCenter(find.descendant(of: calendar, matching: find.text(day))).dx;
    expect(column, greaterThan(previous), reason: day);
    previous = column;
  }
  expect(t.takeException(), isNull);
}

void main() {
  testWidgets('Lịch báo giá tiếng Việt, thứ Hai đầu tuần ở 360×640, chữ 1.3', (t) async {
    await _openQuote(t, 'draft');
    expect(find.text('21/12/2026'), findsOneWidget);
    await _tap(t, 'quote-start');
    _expectVietnameseCalendar(t);
  });

  testWidgets('Lịch Thợ xác nhận thay tiếng Việt, thứ Hai đầu tuần ở 360×640, chữ 1.3', (t) async {
    await _openQuote(t, 'sent');
    await _tap(t, 'quote-on-behalf');
    await _tap(t, 'on-behalf-date');
    _expectVietnameseCalendar(t);
  });
}
