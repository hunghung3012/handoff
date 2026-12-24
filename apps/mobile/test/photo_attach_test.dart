import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/core/network/api_exception.dart';
import 'package:handoff_mobile/src/core/photos/project_photos_repository.dart';
import 'package:handoff_mobile/src/core/result/result.dart';

// PNG 1x1 hợp lệ để ô ảnh vẽ được.
final _png = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01,
  0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41,
  0x54, 0x78, 0xDA, 0x63, 0xFC, 0xCF, 0xC0, 0x50, 0x0F, 0x00, 0x04, 0x85, 0x01, 0x80, 0x84, 0xA9, 0x8C, 0x21, 0x00, 0x00,
  0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

PhotoAttachController _controller({int max = 10, Completer<void>? gate, Set<String> failNames = const {}}) {
  var n = 0;
  return PhotoAttachController(
    max: max,
    tasks: BackgroundTasks(),
    pick: (limit) async => [for (var i = 0; i < limit.clamp(0, 2); i++) UploadFile('anh${n + i}.png', _png)],
    upload: (f, onProgress, cancel) async {
      if (gate != null) await gate.future;
      if (failNames.contains(f.name)) return const Err(ApiException('X', 'mạng lỗi'));
      final id = 'ph-${n++}';
      return Ok(AttachedPhoto(id: id, thumbUrl: 'https://x/$id.jpg'));
    },
  );
}

void main() {
  testWidgets('F1 [2] không truyền camera giữ nguyên nút thêm ảnh và giới hạn cũ', (t) async {
    final photos = _controller(max: 1);
    addTearDown(photos.dispose);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: PhotoAttachField(controller: photos))));
    expect(find.text('Thêm ảnh'), findsOneWidget);
    expect(find.byKey(const Key('photo-camera')), findsNothing);
    await t.tap(find.byKey(const Key('photo-add')));
    await t.pumpAndSettle();
    expect(photos.ids, ['ph-0']);
    expect(find.byKey(const Key('photo-add')), findsNothing);
    expect(find.byKey(const Key('photo-camera')), findsNothing);
  });

  test('chọn → tải ngay → ids theo thứ tự; bỏ 1 ảnh thì không gửi id đó; giới hạn số ảnh', () async {
    final c = _controller(max: 3);
    await c.addPhotos();
    expect(c.ids, ['ph-0', 'ph-1']);
    expect(c.full, isFalse);
    c.remove(c.items.first.id);
    expect(c.ids, ['ph-1']);
    await c.addPhotos(); // còn chỗ 2 ảnh
    expect(c.ids, hasLength(3));
    expect(c.full, isTrue);
    c.dispose();
  });

  test('ảnh lỗi không có id; busy khi đang tải', () async {
    final gate = Completer<void>();
    final c = _controller(gate: gate, failNames: {'anh1.png'});
    final f = c.addPhotos();
    await Future<void>.delayed(Duration.zero);
    expect(c.busy, isTrue);
    gate.complete();
    await f;
    expect(c.busy, isFalse);
    expect(c.ids, ['ph-0']);
    c.dispose();
  });

  testWidgets('hộp ghi lỗi: OK tắt khi ảnh đang tải, trả chữ + id ảnh', (t) async {
    final gate = Completer<void>();
    final photos = _controller(max: 1, gate: gate);
    (List<String>, List<String>)? result;
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => TextButton(
          onPressed: () async => result = await showDialog<(List<String>, List<String>)>(
            context: ctx,
            builder: (_) => TextPhotoDialog(title: 'Ghi lỗi', labels: const ['Mô tả lỗi'], photoLabel: 'Ảnh lỗi', projectId: 'p1', kind: 'handover', photos: photos),
          ),
          child: const Text('mở'),
        ),
      ),
    ));
    await t.tap(find.text('mở'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Gạch mẻ');
    await t.tap(find.byKey(const Key('photo-add')));
    await t.pump();
    expect(t.widget<FilledButton>(find.byKey(const Key('text-photo-ok'))).onPressed, isNull);
    expect(find.byKey(const Key('photo-add')), findsNothing); // max 1
    gate.complete();
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('text-photo-ok')));
    await t.pumpAndSettle();
    expect(result!.$1, ['Gạch mẻ']);
    expect(result!.$2, ['ph-0']);
    photos.dispose();
  });

  testWidgets('PhotoThumbs: hiện ảnh đã lưu từ JSON gateway', (t) async {
    final photos = AttachedPhoto.listFrom([
      {'id': 'a', 'thumbUrl': 'https://x/a.jpg', 'url': 'https://x/a-goc.jpg', 'expiresAt': null},
    ]);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: PhotoThumbs(photos: photos))));
    expect(find.byKey(const Key('thumb-a')), findsOneWidget);
    expect(photos.single.url, 'https://x/a-goc.jpg');
    expect(AttachedPhoto.maybe(null), isNull);
  });
}
