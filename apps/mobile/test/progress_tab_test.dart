import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/core/di/injector.dart';
import 'package:handoff_mobile/src/core/network/api_client.dart';
import 'package:handoff_mobile/src/core/network/api_exception.dart';
import 'package:handoff_mobile/src/core/photos/project_photos_repository.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/payments/data/payments_repository.dart';
import 'package:handoff_mobile/src/features/payments/presentation/payments_tab.dart';

import 'helpers/ui.dart';

final _file = UploadFile('anh.png', base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=',
));

/// F1 [2]: giữ repository thật để kiểm tra cả body gửi gateway.
class _ProgressApi implements ApiClient {
  final writes = <Json>[];
  final history = <Json>[];
  int uploads = 0;
  Completer<void>? uploadGate;
  bool failSave = false;

  Json get progress => {
    'overallPct': '25.00',
    'lines': [
      for (var i = 0; i < 2; i++)
        {'index': i, 'percent': i == 0 ? 50 : 0, 'room': 'Bếp', 'surface': 'wall',
          'normName': i == 0 ? 'Sơn' : 'Ốp', 'quantity': '3', 'unit': 'm2'},
    ],
    'history': history,
  };

  @override
  Future<Result<T>> get<T>(String path, T Function(dynamic json) parse) async => Ok(parse(progress));

  @override
  Future<Result<T>> put<T>(String path, Object? body, T Function(dynamic json) parse) async {
    expect(path, '/v1/projects/p/progress');
    writes.add(body as Json);
    if (failSave) return const Err(ApiException('NETWORK', 'Lỗi kết nối'));
    return Ok(parse(progress));
  }

  @override
  Future<Result<T>> upload<T>(
    String path, {
    required Map<String, String> fields,
    required List<(List<int>, String)> files,
    required T Function(dynamic json) parse,
    void Function(double)? onProgress,
    CancelToken? cancelToken,
  }) async {
    expect(fields['kind'], 'progress');
    await uploadGate?.future;
    return Ok(parse({'items': [{'id': 'ph${++uploads}', 'thumbUrl': 'https://x/a.png'}]}));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _open(WidgetTester t, {bool contractor = true, PickPhotos? camera}) async {
  t.view.physicalSize = const Size(375, 812) * t.view.devicePixelRatio;
  addTearDown(t.view.resetPhysicalSize);
  await t.pumpWidget(uiApp(Scaffold(body: ProgressTab(
    projectId: 'p', isContractor: contractor,
    camera: camera ?? (limit) async => [_file],
    pick: (limit) async => [_file, _file],
  ))));
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, Finder target) async {
  await t.ensureVisible(target);
  await t.pump();
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<void> _showPrompt(WidgetTester t) async {
  final target = find.byKey(const Key('progress-save'));
  await t.ensureVisible(target);
  await t.pump();
  await t.tap(target);
  // Nút lưu vẫn đang chờ lựa chọn trong hộp xác nhận.
  await t.pump();
  await t.pump(const Duration(milliseconds: 500));
}

Future<void> _chooseJob(WidgetTester t, String title) async {
  await _tap(t, find.byKey(const Key('progress-job')).last);
  await t.tapAt(t.getCenter(find.text(title).last));
  await t.pumpAndSettle();
}

void main() {
  late _ProgressApi api;
  final save = find.byKey(const Key('progress-save'));
  final camera = find.byKey(const Key('photo-camera'));
  final gallery = find.byKey(const Key('photo-add'));
  setUp(() {
    api = _ProgressApi();
    getIt
      ..registerSingleton(BackgroundTasks())
      ..registerSingleton(SwrCache())
      ..registerSingleton(PaymentsRepository(api))
      ..registerSingleton(ProjectPhotosRepository(api));
  });
  tearDown(() => getIt.reset());

  testWidgets('F1 [2] chụp tiếp, áp nhãn cả lượt, sửa riêng và chỉ lưu ảnh', (t) async {
    await _open(t);
    expect(t.widget<AppButton>(save).isButtonDisabled, isTrue);
    await _tap(t, camera);
    expect(find.text('Chụp tiếp'), findsOneWidget);
    await _tap(t, camera);
    await _tap(t, find.byKey(const Key('stage-before')));
    await _tap(t, find.byKey(const Key('photo-item-1')));
    await _chooseJob(t, '2. Bếp · Tường · Ốp');
    await _tap(t, find.byKey(const Key('stage-after')).last);
    await _tap(t, find.widgetWithText(AppButton, 'Áp dụng cho ảnh này'));
    await _tap(t, save);
    expect(api.writes.single, {
      'lines': [],
      'photoIds': ['ph1', 'ph2'],
      'photoTags': [
        {'photoId': 'ph1', 'lineIndex': 0, 'stage': 'before'},
        {'photoId': 'ph2', 'lineIndex': 1, 'stage': 'after'},
      ],
    });
    expect(t.widget<AppButton>(save).isButtonDisabled, isTrue);
  });

  testWidgets('F1 [2] từ chối quyền chụp vẫn chọn được ảnh chung từ máy', (t) async {
    await _open(t, camera: (_) async => throw PlatformException(code: 'camera_access_denied'));
    await _tap(t, camera);
    expect(find.textContaining('Chưa được phép dùng máy ảnh'), findsOneWidget);
    await _tap(t, gallery);
    await _chooseJob(t, 'Ảnh chung');
    await _tap(t, find.byKey(const Key('photo-remove-0')));
    await _tap(t, save);
    expect(api.writes.single['photoTags'], [{'photoId': 'ph2', 'stage': 'during'}]);
  });

  testWidgets('F1 [2] chờ tải, giữ việc của ảnh và không mất bản nháp khi lưu lỗi', (t) async {
    api.uploadGate = Completer<void>();
    await _open(t);
    await t.tap(camera);
    await t.pump();
    expect(t.widget<AppButton>(save).isButtonDisabled, isTrue);
    api.uploadGate!.complete();
    await t.pumpAndSettle();
    t.widget<Slider>(find.byType(Slider).last).onChanged!(30);
    await t.pump();
    api.failSave = true;
    await _tap(t, save);
    expect(find.text('Lỗi kết nối'), findsOneWidget);
    expect(api.writes.single['photoTags'], [{'photoId': 'ph1', 'lineIndex': 0, 'stage': 'during'}]);
    api.failSave = false;
    await _tap(t, save);
    expect(api.writes, hasLength(2));
    expect(api.writes.first, api.writes.last);
    expect(api.uploads, 1);
  });

  testWidgets('F1 [2] 100% nhắc chụp và tự gắn Xong đúng dòng', (t) async {
    await _open(t);
    t.widget<Slider>(find.byType(Slider).last).onChanged!(100);
    await t.pump();
    await _showPrompt(t);
    expect(find.text('Chụp ảnh hoàn thành?'), findsOneWidget);
    await t.tapAt(t.getCenter(find.text('Chụp')));
    await t.pumpAndSettle();
    expect(api.writes.single['lines'], [{'index': 1, 'percent': 100}]);
    expect(api.writes.single['photoTags'], [{'photoId': 'ph1', 'lineIndex': 1, 'stage': 'after'}]);
  });

  testWidgets('F1 [2] Để sau vẫn lưu, đã có ảnh Xong thì không nhắc lại', (t) async {
    api.history.add({
      'changes': [], 'overallPct': '25.00', 'workDate': '2026-02-05',
      'photos': [{'id': 'ph', 'thumbUrl': 'https://x/a.png', 'lineIndex': 0, 'stage': 'after'}],
    });
    await _open(t);
    for (final slider in t.widgetList<Slider>(find.byType(Slider))) {
      slider.onChanged!(100);
    }
    await t.pump();
    await _showPrompt(t);
    expect(find.text('2. Bếp · Tường · Ốp'), findsOneWidget);
    await t.tapAt(t.getCenter(find.text('Để sau')));
    await t.pumpAndSettle();
    expect(api.writes.single['lines'], hasLength(2));
    expect(api.uploads, 0);
  });

  testWidgets('F1 [2] kéo về mức cũ, chỉ ghi số thợ hoặc ghi chú', (t) async {
    await _open(t);
    final change = t.widget<Slider>(find.byType(Slider).first).onChanged!;
    change(75);
    change(50);
    await t.pump();
    expect(t.widget<AppButton>(save).isButtonDisabled, isTrue);
    final workers = find.byKey(const Key('progress-workers'));
    await t.enterText(workers, '101');
    await t.pump();
    expect(t.widget<AppButton>(save).isButtonDisabled, isTrue);
    await t.enterText(workers, '0');
    await t.pump();
    await _tap(t, save);
    expect(api.writes.single, {'lines': [], 'workers': 0});
    await t.enterText(find.byType(TextField).last, '  Nghỉ mưa  ');
    await t.pump();
    await _tap(t, save);
    expect(api.writes.last, {'lines': [], 'note': 'Nghỉ mưa'});
  });

  testWidgets('F1 [2] khách xem nhãn, tên việc và ảnh cũ, không có nút sửa', (t) async {
    api.history.addAll([
      {'workDate': '2026-02-05', 'workers': 3, 'changes': [], 'overallPct': '25.00',
        'photos': [{'id': 'a', 'thumbUrl': 'https://x/a.png', 'lineIndex': 1, 'stage': 'before'}]},
      {'createdAt': '2025-01-01T01:00:00Z', 'changes': [], 'overallPct': '0.00',
        'photos': [{'id': 'b', 'thumbUrl': 'https://x/b.png'}]},
    ]);
    await _open(t, contractor: false);
    expect(find.textContaining('05/02/2026 · 3 thợ'), findsOneWidget);
    expect(find.text('Trước'), findsOneWidget);
    expect(find.text('2. Bếp · Tường · Ốp'), findsOneWidget);
    expect(find.text('Ảnh chung'), findsOneWidget);
    expect(find.byType(PhotoThumbs), findsNWidgets(2));
    expect(save, findsNothing);
    expect(camera, findsNothing);
    expect(gallery, findsNothing);
  });
}
