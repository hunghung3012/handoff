import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/core/di/injector.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/core/session/session_cubit.dart';
import 'package:handoff_mobile/src/features/estimates/presentation/estimates_tab.dart';
import 'package:handoff_mobile/src/features/room_conditions/data/room_conditions_repository.dart';
import 'package:handoff_mobile/src/features/room_conditions/domain/room_condition.dart';
import 'package:handoff_mobile/src/features/room_conditions/presentation/room_condition_controller.dart';
import 'package:handoff_mobile/src/features/room_conditions/presentation/room_condition_screen.dart';
import 'package:handoff_mobile/src/features/room_conditions/presentation/room_conditions_summary.dart';
import 'package:handoff_mobile/src/features/rooms/presentation/rooms_tab.dart';

import 'helpers/fake_api.dart';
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
  String roomId = 'r1',
  String roomName = 'Phòng ngủ',
  bool running = false,
  int percent = 100,
  List<Map<String, dynamic>> findings = const [],
  List<Map<String, dynamic>> photos = const [],
  String? confirmedAt,
  bool needsConfirm = true,
}) => {
  'roomId': roomId,
  'roomName': roomName,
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
  _Repo(this.gets);
  final List<Map<String, dynamic>> gets;
  final calls = <String>[];
  int _i = 0;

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

/// B6 [4]: tạo RoomCondition nhanh cho unit test tóm tắt.
RoomCondition _rc(
  String id,
  String name, {
  int photoCount = 1,
  bool running = false,
  bool confirmed = true,
  bool needsConfirm = false,
  List<(String label, String vi)> checked = const [],
}) => RoomCondition(
  roomId: id,
  roomName: name,
  photoCount: photoCount,
  progress: ConditionProgress(running: running, percent: running ? 50 : 100),
  confirmedAt: confirmed ? '2026-12-17T10:00:00Z' : null,
  needsConfirm: needsConfirm,
  findings: [
    for (final (l, vi) in checked)
      ConditionFinding(label: l, labelVi: vi, checked: true, photoCount: 1, regionCount: 1, maxConfidence: 0.9),
  ],
);

void main() {
  group('conditionsSummaryText', () {
    test('0 phòng → null; có phòng nhưng chưa có ảnh → chưa khảo sát', () {
      expect(conditionsSummaryText(const [], const {}), isNull);
      expect(conditionsSummaryText(const [('r1', 'Phòng ngủ')], const {}), 'Hiện trạng tường: chưa khảo sát');
      expect(
        conditionsSummaryText(const [('r1', 'Phòng ngủ')], {'r1': _rc('r1', 'Phòng ngủ', photoCount: 0)}),
        'Hiện trạng tường: chưa khảo sát',
      );
    });

    test('1 phòng có 2 lỗi tick + chưa xác nhận → đúng chuỗi ví dụ', () {
      final text = conditionsSummaryText(const [('r1', 'Phòng ngủ')], {
        'r1': _rc(
          'r1',
          'Phòng ngủ',
          confirmed: false,
          needsConfirm: true,
          checked: const [('Dampness', 'Ẩm thấm'), ('Minor_Crack', 'Nứt nhỏ')],
        ),
      });
      expect(text, 'Hiện trạng tường: Phòng ngủ (Ẩm thấm, Nứt nhỏ) · 1 phòng chưa xác nhận');
    });

    test('3 phòng có lỗi → nêu 2 phòng + "+1 phòng có lỗi"; phòng 3 lỗi → "(A, B, +1)"', () {
      final text = conditionsSummaryText(
        const [('r1', 'Phòng ngủ'), ('r2', 'Bếp'), ('r3', 'Khách')],
        {
          'r1': _rc('r1', 'Phòng ngủ', checked: const [('A', 'A'), ('B', 'B'), ('C', 'C')]),
          'r2': _rc('r2', 'Bếp', checked: const [('D', 'D')]),
          'r3': _rc('r3', 'Khách', checked: const [('E', 'E')]),
        },
      );
      expect(text, 'Hiện trạng tường: Phòng ngủ (A, B, +1) · Bếp (D) · +1 phòng có lỗi');
    });

    test('có phòng đang chạy → có phần N phòng đang phân tích', () {
      final text = conditionsSummaryText(const [('r1', 'Phòng ngủ')], {
        'r1': _rc(
          'r1',
          'Phòng ngủ',
          running: true,
          confirmed: false,
          needsConfirm: true,
          checked: const [('Minor_Crack', 'Nứt nhỏ')],
        ),
      });
      expect(text, 'Hiện trạng tường: Phòng ngủ (Nứt nhỏ) · 1 phòng đang phân tích · 1 phòng chưa xác nhận');
    });

    test('có ảnh, không lỗi, đã xác nhận hết → không thấy lỗi rõ', () {
      final text = conditionsSummaryText(const [('r1', 'Phòng ngủ')], {'r1': _rc('r1', 'Phòng ngủ')});
      expect(text, 'Hiện trạng tường: không thấy lỗi rõ');
    });
  });

  testWidgets('tab Dự toán: thẻ tóm tắt nằm trên Chat AI, không còn mục lớn, bấm Chi tiết gọi onOpenRooms', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1000));
    await bootWithFakeApi({
      'GET /v1/projects/p1/estimates': (_) => {'items': const []},
      'GET /v1/projects/p1/rooms': (_) => {
        'items': [
          {'id': 'r1', 'name': 'Phòng ngủ', 'kind': 'bedroom'},
        ],
      },
      'GET /v1/projects/p1/room-conditions': (_) => {
        'items': [
          _cond(
            findings: [_finding('Dampness', 'Ẩm thấm', 0.91), _finding('Minor_Crack', 'Nứt nhỏ', 0.85)],
          ),
        ],
      },
    }, signIn: false);

    var openedRooms = false;
    await t.pumpWidget(
      uiApp(
        Scaffold(
          body: EstimatesTab(projectId: 'p1', onOpenRooms: () => openedRooms = true),
        ),
      ),
    );
    await t.pumpAndSettle();

    expect(find.byKey(const Key('room-conditions')), findsNothing);
    final summaryFinder = find.byKey(const Key('conditions-summary'));
    final assistantFinder = find.byKey(const Key('open-assistant'));
    expect(summaryFinder, findsOneWidget);
    expect(assistantFinder, findsOneWidget);
    expect(t.getTopLeft(summaryFinder).dy, lessThan(t.getTopLeft(assistantFinder).dy));
    expect(
      find.text('Hiện trạng tường: Phòng ngủ (Ẩm thấm, Nứt nhỏ) · 1 phòng chưa xác nhận', findRichText: true),
      findsOneWidget,
    );

    await t.tap(find.byKey(const Key('conditions-summary-open')));
    await t.pump();
    expect(openedRooms, isTrue);
    await getIt<SessionCubit>().close();
  });

  testWidgets('tab Khu vực (thợ): hiện lỗi, %, nút chụp, và bấm khối mở RoomConditionScreen', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1200));
    await bootWithFakeApi({
      'GET /v1/projects/p1/rooms': (_) => {
        'items': [
          {'id': 'r1', 'name': 'Phòng ngủ', 'kind': 'bedroom'},
          {'id': 'r2', 'name': 'Phòng khách', 'kind': 'living'},
          {'id': 'r3', 'name': 'Bếp', 'kind': 'kitchen'},
        ],
      },
      'GET /v1/projects/p1/photos?kind=measure': (_) => {'items': const []},
      'GET /v1/projects/p1/room-conditions': (_) => {
        'items': [
          _cond(
            roomId: 'r1',
            roomName: 'Phòng ngủ',
            findings: [_finding('Minor_Crack', 'Nứt nhỏ', 0.91)],
          ),
          _cond(roomId: 'r2', roomName: 'Phòng khách', running: true, percent: 50),
        ],
      },
      'GET /v1/projects/p1/rooms/r1/condition': (_) => _cond(
        roomId: 'r1',
        roomName: 'Phòng ngủ',
        findings: [_finding('Minor_Crack', 'Nứt nhỏ', 0.91)],
        photos: [_photo('c1', labels: ['Minor_Crack'])],
      ),
    }, signIn: false);

    await t.pumpWidget(uiApp(const RoomsTab(projectId: 'p1', canEdit: true)));
    await t.pump();
    await t.pump();

    final r1 = find.byKey(const Key('room-condition-r1'));
    final r2 = find.byKey(const Key('room-condition-r2'));
    final r3 = find.byKey(const Key('room-condition-r3'));
    expect(r1, findsOneWidget);
    expect(r2, findsOneWidget);
    expect(r3, findsOneWidget);
    expect(find.descendant(of: r1, matching: find.text('Nứt nhỏ')), findsOneWidget);
    expect(find.descendant(of: r2, matching: find.byKey(const Key('condition-percent'))), findsOneWidget);
    expect(find.descendant(of: r2, matching: find.text('50%')), findsWidgets);
    expect(find.descendant(of: r3, matching: find.text('+ Chụp tình trạng tường')), findsOneWidget);

    await t.tap(r1);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(RoomConditionScreen), findsOneWidget);

    // Huỷ widget tree để timer polling trong RoomsTab được dispose sạch.
    await t.pumpWidget(const SizedBox.shrink());
    await getIt<SessionCubit>().close();
  });

  testWidgets('tab Khu vực (khách): ẩn khối khi phòng chưa có ảnh, chỉ hiện phòng đã có ảnh', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1000));
    await bootWithFakeApi({
      'GET /v1/projects/p1/rooms': (_) => {
        'items': [
          {'id': 'r1', 'name': 'Phòng ngủ', 'kind': 'bedroom'},
          {'id': 'r2', 'name': 'Bếp', 'kind': 'kitchen'},
        ],
      },
      'GET /v1/projects/p1/photos?kind=measure': (_) => {'items': const []},
      'GET /v1/projects/p1/room-conditions': (_) => {
        'items': [
          _cond(
            roomId: 'r1',
            roomName: 'Phòng ngủ',
            confirmedAt: '2026-12-17T10:00:00Z',
            needsConfirm: false,
            findings: [_finding('Minor_Crack', 'Nứt nhỏ', 0.91)],
          ),
        ],
      },
    }, role: UserRole.client, signIn: false);

    await t.pumpWidget(uiApp(const RoomsTab(projectId: 'p1', canEdit: false)));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('room-condition-r1')), findsOneWidget);
    expect(find.byKey(const Key('room-condition-r2')), findsNothing);
    expect(find.text('+ Chụp tình trạng tường'), findsNothing);
    await getIt<SessionCubit>().close();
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
