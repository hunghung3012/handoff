import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/core/maps/geo_point.dart';
import 'package:handoff_mobile/src/core/result/result.dart';
import 'package:handoff_mobile/src/features/projects/data/projects_repository.dart';
import 'package:handoff_mobile/src/features/projects/domain/project.dart';
import 'package:handoff_mobile/src/features/projects/presentation/projects_screen.dart';

import 'helpers/ui.dart';

class _FakeRepo implements ProjectsRepository {
  @override
  Future<Result<Map<String, dynamic>>> priceRegion(String id, String? region) => throw UnimplementedError();

  final acts = <(String, String)>[];
  List<Project> items = [
    Project(
      id: 'p1',
      name: 'Sơn phòng ngủ',
      address: 'Cầu Giấy',
      status: 'surveying',
      counterpartName: 'Anh Nam',
      valueVnd: 19440000,
      valueSource: 'estimate',
      createdAt: DateTime(2026, 10, 30),
    ),
    const Project(id: 'p2', name: 'Lát sàn bếp', address: 'Đống Đa', status: 'surveying', clientUid: 'kh1'),
    const Project(
      id: 'p3',
      name: 'Cải tạo WC',
      address: 'Hà Đông',
      status: 'contracted',
      clientUid: 'kh2',
      valueVnd: 4200000,
      valueSource: 'contract',
    ),
  ];

  @override
  Future<Result<List<Project>>> list() async => Ok(items);

  @override
  Future<Result<Map<String, dynamic>>> act(String id, String action) async {
    acts.add((id, action));
    items = [
      for (final p in items) p.id == id ? Project(id: p.id, name: p.name, address: p.address, status: 'cancelled') : p,
    ];
    return const Ok({});
  }

  @override
  Future<Result<Map<String, dynamic>>> get(String id) => throw UnimplementedError();

  @override
  Future<Result<Project>> create({
    required String clientId,
    required String name,
    required String address,
    Place? location,
  }) => throw UnimplementedError();
}

Future<void> _tap(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.pumpAndSettle();
  await t.tap(find.byKey(Key(key)));
}

void main() {
  Future<_FakeRepo> pump(WidgetTester t, {bool contractor = true}) async {
    final repo = _FakeRepo();
    await t.binding.setSurfaceSize(const Size(500, 1000));
    await t.pumpWidget(uiApp(ProjectsScreen(canCreate: contractor, repo: repo)));
    await t.pumpAndSettle();
    return repo;
  }

  testWidgets('chip 8 trạng thái có số đếm, mặc định mục đầu có dự án; thẻ có giá trị + khách + lời mời', (t) async {
    await pump(t);
    for (final s in ProjectStatus.values) {
      expect(find.byKey(Key('chip-${s.code}')), findsOneWidget);
    }
    expect(find.text('Sơn phòng ngủ'), findsOneWidget);
    expect(find.text('Lát sàn bếp'), findsOneWidget);
    expect(find.text('Cải tạo WC'), findsNothing);
    expect(find.text('VND 19,440,000'), findsOneWidget);
    expect(find.text('Theo dự toán'), findsOneWidget);
    expect(find.text('Chưa có giá'), findsOneWidget);
    expect(find.text('Anh Nam'), findsOneWidget);
    expect(find.text('Chờ khách nhận lời mời'), findsOneWidget);
    expect(find.text('30/10/2026'), findsOneWidget);

    await _tap(t, 'chip-contracted');
    await t.pumpAndSettle();
    expect(find.text('Cải tạo WC'), findsOneWidget);
    expect(find.text('Giá trị HĐ'), findsOneWidget);

    await _tap(t, 'chip-closed');
    await t.pumpAndSettle();
    expect(find.text('Không có dự án ở mục này'), findsOneWidget);
  });

  testWidgets('tìm kiếm trên mọi trạng thái', (t) async {
    await pump(t);
    await t.tap(find.byKey(const Key('toggle-search')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('project-search')), 'wc');
    await t.pumpAndSettle();
    expect(find.text('Cải tạo WC'), findsOneWidget);
    expect(find.text('Sơn phòng ngủ'), findsNothing);
  });

  testWidgets('sheet trạng thái: bước tự chuyển chỉ báo cách tới; huỷ dự án phải xác nhận rồi gọi gateway', (t) async {
    final repo = await pump(t);
    await t.tap(find.byKey(const Key('status-tag')).first);
    await t.pumpAndSettle();
    expect(find.text('Trạng thái'), findsOneWidget);

    await _tap(t, 'status-contracted');
    await t.pump();
    expect(find.text(ProjectStatus.contracted.howTo), findsWidgets);
    expect(repo.acts, isEmpty);
    await t.pump(const Duration(seconds: 5)); // chờ SnackBar tắt
    await t.pumpAndSettle();

    await _tap(t, 'status-cancelled');
    await t.pumpAndSettle();
    expect(find.text('Huỷ dự án?'), findsOneWidget);
    await t.tap(find.text('Huỷ dự án'));
    await t.pumpAndSettle();
    expect(repo.acts, [('p1', 'cancel')]);
    expect(find.text('Sơn phòng ngủ'), findsOneWidget, reason: 'chuyển sang mục Huỷ và thấy dự án vừa huỷ');
  });

  testWidgets('khách: không có nút + Mới, không đổi trạng thái được', (t) async {
    final repo = await pump(t, contractor: false);
    expect(find.byKey(const Key('new-project')), findsNothing);
    await t.tap(find.byKey(const Key('status-tag')).first);
    await t.pumpAndSettle();
    await _tap(t, 'status-cancelled');
    await t.pumpAndSettle();
    expect(repo.acts, isEmpty);
  });
}
