import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/room_conditions/data/room_conditions_repository.dart';
import 'package:handoff_mobile/src/features/room_conditions/domain/room_condition.dart';
import 'package:handoff_mobile/src/features/room_conditions/presentation/room_condition_controller.dart';
import 'package:handoff_mobile/src/features/room_conditions/presentation/room_condition_screen.dart';
import 'package:handoff_mobile/src/features/room_conditions/presentation/room_conditions_section.dart';

import 'helpers/ui.dart';

Map<String, dynamic> _finding(
  String label,
  String vi,
  double p, {
  bool checked = true,
  List<String> ids = const ['c1'],
}) => {
  'label': label,
  'labelVi': vi,
  'checked': checked,
  'photoCount': ids.length,
  'regionCount': ids.length * 2,
  'maxConfidence': p,
  'photoIds': ids,
};

Map<String, dynamic> _photo(String id, {String status = 'done', List<String> labels = const []}) => {
  'id': id,
  'status': status,
  'thumbUrl': 'https://x/$id-t.jpg',
  'url': 'https://x/$id.jpg',
  'width': 800,
  'height': 600,
  'tiles': [
    for (final l in labels)
      {
        'row': 0,
        'col': 1,
        'box': [0.33, 0, 0.67, 0.33],
        'label': l,
        'labelVi': l,
        'confidence': 0.9,
        'uncertain': false,
      },
  ],
  'findings': [
    for (final l in labels)
      {
        'label': l,
        'labelVi': l,
        'maxConfidence': 0.9,
        'wholeImage': false,
        'tiles': [
          [0, 1],
        ],
      },
  ],
};

Map<String, dynamic> _cond({
  bool running = false,
  int percent = 100,
  List<Map<String, dynamic>> findings = const [],
  List<Map<String, dynamic>> photos = const [],
  String? confirmedAt,
  bool needsConfirm = true,
}) => {
  'roomId': 'r1',
  'roomName': 'Phòng ngủ',
  'photoCount': photos.isEmpty ? 2 : photos.length,
  'progress': {'batchTotal': 2, 'batchDone': running ? 1 : 2, 'batchFailed': 0, 'percent': percent, 'running': running},
  'findings': findings,
  'confirmedAt': confirmedAt,
  'needsConfirm': needsConfirm,
  'thumbs': [
    {'id': 'c1', 'thumbUrl': 'https://x/t.jpg', 'status': 'done', 'hasDefect': true},
  ],
  'photos': photos,
};

/// Repository giả: [gets] trả lần lượt (lần cuối lặp lại), ghi lại thao tác.
class _Repo implements RoomConditionsRepository {
  _Repo(this.gets, {this.listed = const []});
  final List<Map<String, dynamic>> gets;
  final List<Map<String, dynamic>> listed;
  final calls = <String>[];
  int _i = 0;

  @override
  Future<Result<List<RoomCondition>>> list(String projectId) async =>
      Ok([for (final j in listed) RoomCondition.fromJson(j)]);

  @override
  Future<Result<RoomCondition>> get(String projectId, String roomId) async {
    final j = gets[_i < gets.length ? _i : gets.length - 1];
    _i++;
    return Ok(RoomCondition.fromJson(j));
  }

  @override
  Future<Result<RoomCondition>> setFinding(
    String projectId,
    String roomId,
    String label, {
    required bool checked,
  }) async {
    calls.add('tick $label $checked');
    final j = Map<String, dynamic>.from(gets.last);
    j['findings'] = [
      for (final f in j['findings'] as List)
        if ((f as Map<String, dynamic>)['label'] == label) <String, dynamic>{...f, 'checked': checked} else f,
    ];
    gets[gets.length - 1] = j; // lần hỏi lại sau giữ tick như server
    return Ok(RoomCondition.fromJson(j));
  }

  @override
  Future<Result<RoomCondition>> confirm(String projectId, String roomId) async {
    calls.add('confirm');
    return Ok(RoomCondition.fromJson({...gets.last, 'confirmedAt': '2026-12-17T10:00:00Z', 'needsConfirm': false}));
  }

  @override
  Future<Result<RoomCondition>> addPhotos(String projectId, String roomId, List<String> photoIds) async {
    calls.add('add ${photoIds.join(',')}');
    return Ok(RoomCondition.fromJson(gets.first));
  }

  @override
  noSuchMethod(Invocation i) => throw UnimplementedError('${i.memberName}');
}

RoomConditionController _ctl(_Repo repo, {List<UploadFile> picked = const []}) => RoomConditionController(
  repo: repo,
  projectId: 'p1',
  roomId: 'r1',
  pollEvery: const Duration(milliseconds: 100),
  pick: (_) async => picked,
  uploadPhoto: (bytes, name) async => Ok('ph-$name'),
);

void main() {
  testWidgets('mục ngoài tab Dự toán: khu vực chưa có ảnh có nút thêm, khu vực đang phân tích hiện %', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1000));
    final repo = _Repo(
      const [],
      listed: [
        _cond(running: true, percent: 50, findings: [_finding('Minor_Crack', 'Nứt nhỏ', 0.91)]),
      ],
    );
    await t.pumpWidget(
      uiApp(
        Scaffold(
          body: RoomConditionsSection(
            projectId: 'p1',
            repo: repo,
            pollEvery: const Duration(hours: 1),
            loadRooms: () async => const Ok([('r1', 'Phòng ngủ'), ('r2', 'Bếp')]),
            uploadPhoto: (_, _, _) async => const Ok('x'),
          ),
        ),
      ),
    );
    await t.pump();
    await t.pump();
    expect(find.text('Tình trạng phòng'), findsOneWidget);
    expect(find.byKey(const Key('condition-percent')), findsOneWidget);
    expect(find.text('50%'), findsWidgets);
    expect(find.text('Nứt nhỏ'), findsOneWidget);
    expect(find.text('+ Thêm ảnh tình trạng'), findsOneWidget, reason: 'Bếp chưa có ảnh');
  });

  testWidgets('trang tình trạng: lỗi hiện dần khi phân tích, mặc định tick, bỏ tick, xác nhận', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1200));
    final repo = _Repo([
      _cond(
        running: true,
        percent: 50,
        findings: [_finding('Minor_Crack', 'Nứt nhỏ', 0.91)],
        photos: [
          _photo('c1', labels: ['Minor_Crack']),
          _photo('c2', status: 'processing'),
        ],
      ),
      _cond(
        findings: [
          _finding('Minor_Crack', 'Nứt nhỏ', 0.91),
          _finding('Dampness', 'Ẩm, thấm nước', 0.78, ids: ['c2']),
        ],
        photos: [
          _photo('c1', labels: ['Minor_Crack']),
          _photo('c2', labels: ['Dampness']),
        ],
      ),
    ]);
    final ctl = _ctl(repo);
    await t.pumpWidget(uiApp(RoomConditionScreen(controller: ctl)));
    await t.pump();
    await t.pump();
    expect(find.byKey(const Key('condition-progress')), findsOneWidget);
    expect(find.text('Nứt nhỏ'), findsOneWidget);
    expect(find.text('Ẩm, thấm nước'), findsNothing, reason: 'ảnh 2 chưa xong');

    await t.pump(const Duration(milliseconds: 150)); // hỏi lại → ảnh 2 xong, lỗi mới hiện thêm
    await t.pump();
    expect(find.text('Ẩm, thấm nước'), findsOneWidget);
    expect(find.byKey(const Key('condition-progress')), findsNothing);
    final tick = t.widget<Checkbox>(find.byKey(const Key('tick-Dampness')));
    expect(tick.value, isTrue, reason: 'mặc định đã tick');

    await t.tap(find.byKey(const Key('tick-Dampness')));
    await t.pump();
    await t.pump();
    expect(repo.calls, ['tick Dampness false']);
    expect(t.widget<Checkbox>(find.byKey(const Key('tick-Dampness'))).value, isFalse);
    expect(find.text('Xác nhận tình trạng (1 lỗi)'), findsOneWidget);

    await t.tap(find.byKey(const Key('condition-confirm')));
    await t.pump();
    await t.pump();
    expect(repo.calls.last, 'confirm');
    expect(find.text('Đã xác nhận'), findsOneWidget);
    ctl.dispose();
  });

  testWidgets('bấm 1 lỗi → xem các ảnh có lỗi đó, ô "Giữ lỗi này"', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1200));
    final repo = _Repo([
      _cond(
        findings: [
          _finding('Minor_Crack', 'Nứt nhỏ', 0.91, ids: ['c1', 'c2']),
        ],
        photos: [
          _photo('c1', labels: ['Minor_Crack']),
          _photo('c2', labels: ['Minor_Crack', 'Stain']),
          _photo('c3'),
        ],
      ),
    ]);
    final ctl = _ctl(repo);
    await t.pumpWidget(uiApp(RoomConditionScreen(controller: ctl)));
    await t.pump();
    await t.pump();
    await t.tap(find.byKey(const Key('finding-Minor_Crack')));
    await t.pumpAndSettle();
    expect(find.text('Ảnh 1 / 2'), findsOneWidget, reason: 'chỉ ảnh có nứt nhỏ');
    expect(find.text('Minor_Crack 90%'), findsWidgets, reason: 'khung + nhãn trên ảnh');
    await t.tap(find.byKey(const Key('keep-finding')));
    await t.pump();
    await t.pump();
    expect(repo.calls, ['tick Minor_Crack false']);
    ctl.dispose();
  });

  testWidgets('thêm ảnh: tải từng ảnh lên rồi gửi đánh giá', (t) async {
    final repo = _Repo([
      _cond(running: true, percent: 0, photos: [_photo('c1', status: 'processing')]),
    ]);
    final ctl = _ctl(repo, picked: [UploadFile('a.jpg', Uint8List(3)), UploadFile('b.jpg', Uint8List(3))]);
    expect(await ctl.addPhotos(), isNull);
    expect(repo.calls, ['add ph-a.jpg,ph-b.jpg']);
    expect(ctl.running, isTrue);
    ctl.dispose();
  });
}
