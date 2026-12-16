// Chụp màn hình bằng flutter test (không cần máy ảo): nạp font thật (Roboto, Material/Cupertino icons) rồi ghi PNG.
// Chạy: flutter test screenshots/<tên>_shot.dart → ảnh ở build/screenshots/. Không nằm trong test/ nên không chạy cùng bộ test.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';

const phone = Size(393, 852);

/// Đổi để chụp kiểu khác (vd. web rộng): SHOT_SIZE=1920x1000.
final shotSize = () {
  final v = Platform.environment['SHOT_SIZE']?.split('x');
  return v == null ? phone : Size(double.parse(v[0]), double.parse(v[1]));
}();

Future<void> _font(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    loader.addFont(File(f).readAsBytes().then((b) => ByteData.view(b.buffer)));
  }
  await loader.load();
}

Future<void> loadFonts() async {
  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? '';
  await _font('Roboto', [
    for (final w in ['Regular', 'Medium', 'Bold', 'Light', 'Black']) 'assets/fonts/Roboto/Roboto-$w.ttf',
  ]);
  await _font('MaterialIcons', ['$flutterRoot/bin/cache/artifacts/material_fonts/materialicons-regular.otf']);
  final pubCache = Platform.environment['PUB_CACHE'] ?? '${Platform.environment['LOCALAPPDATA']}/Pub/Cache';
  final cup = Directory(
    '$pubCache/hosted/pub.dev',
  ).listSync().whereType<Directory>().where((d) => d.path.contains('cupertino_icons-')).toList();
  if (cup.isNotEmpty) {
    await _font('packages/cupertino_icons/CupertinoIcons', ['${cup.last.path}/assets/CupertinoIcons.ttf']);
  }
}

/// Dựng [home] trong khung điện thoại 393×852 (tỉ lệ 2x) với theme thật rồi lưu build/screenshots/[name].png.
Future<void> shoot(
  WidgetTester t,
  String name,
  Widget home, {
  Future<void> Function(WidgetTester t)? before,
  bool wrap = true,
}) async {
  await t.runAsync(loadFonts);
  t.view.physicalSize = shotSize * 2;
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  final key = GlobalKey();
  await t.pumpWidget(
    RepaintBoundary(
      key: key,
      child: wrap
          ? AppUiScope(
              builder: (_, theme) => MaterialApp(debugShowCheckedModeBanner: false, theme: theme, home: home),
            )
          : home,
    ),
  );
  await settle(t);
  if (before != null) await before(t);
  await settle(t);
  await t.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await boundary.toImage(pixelRatio: 2);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    final f = File('build/screenshots/$name.png')..createSync(recursive: true);
    f.writeAsBytesSync(png!.buffer.asUint8List());
  });
}

/// Như pumpAndSettle nhưng không treo khi có hoạt ảnh lặp (thanh tiến trình, shimmer).
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}
