import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';

import 'helpers/ui.dart';

void main() {
  testWidgets('widget chép từ app cũ dựng được trong AppUiScope', (t) async {
    var tapped = 0;
    await t.pumpWidget(
      uiApp(
        Scaffold(
          body: Column(
            children: [
              const AppText('Dự án', fontSize: 26, fontWeight: FontWeight.w700),
              AppButton(title: '+ Mới', width: 80, height: 36, onPressed: () => tapped++),
              AppCircleButton(icon: const Icon(Icons.search_rounded), onTap: () => tapped++),
              Assets.icons.icInvoice.svg(width: 20, color: ColorName.primary),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Dự án'), findsOneWidget);
    await t.tap(find.text('+ Mới'));
    await t.tap(find.byIcon(Icons.search_rounded));
    expect(tapped, 2);
    expect(find.byType(SvgPicture), findsOneWidget);
  });

  testWidgets('theme dùng màu chính và font Roboto của app cũ', (t) async {
    late ThemeData theme;
    await t.pumpWidget(
      AppUiScope(
        builder: (_, th) {
          theme = th;
          return const SizedBox();
        },
      ),
    );
    expect(theme.primaryColor, ColorName.primary);
    expect(theme.textTheme.bodyMedium?.fontFamily, FontFamily.roboto);
  });

  test('màn web rộng: tỉ lệ phóng bị chặn, điện thoại giữ khung 393×852', () {
    expect(AppUiScope.designFor(const Size(393, 852)), AppUiScope.designSize);
    expect(AppUiScope.designFor(const Size(430, 932)), AppUiScope.designSize, reason: 'điện thoại to vẫn phóng như app cũ');
    final web = AppUiScope.designFor(const Size(1920, 1000));
    expect(1920 / web.width, closeTo(AppUiScope.maxScale, 1e-9));
    expect(1000 / web.height, lessThanOrEqualTo(AppUiScope.maxScale));
  });

  test('định dạng tiền và chữ như app cũ', () {
    expect(19440000.0.formattedPrice, '19,440,000');
    expect('hello world'.getTextByCasing(TextCaseType.capitalized), 'Hello World');
    expect(displayPhone('+84912345678'), '0912 345 678');
    expect(DateTime(2026, 10, 30).localized, '30/10/2026');
  });
}
