import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/common.dart';
import 'package:handoff_mobile/src/core/di/injector.dart';
import 'package:handoff_mobile/src/core/session/session_cubit.dart';
import 'package:handoff_mobile/src/features/projects/presentation/project_detail_screen.dart';

import 'helpers/fake_api.dart';

final _project = <String, dynamic>{
  'id': 'p1',
  'clientId': 'c1',
  'name': 'Sơn phòng ngủ',
  'address': 'Cầu Giấy',
  'status': 'surveying',
  'rooms': <Object>[],
  'createdAt': '2026-10-30T08:00:00Z',
};

Routes _routes({Map<String, dynamic>? project}) => {
  '/v1/projects/p1': (_) => project ?? _project,
  '/v1/clients/c1': (_) => {'id': 'c1', 'name': 'Nguyễn Văn Anh', 'phoneE164': '+84912345678'},
  '/v1/projects/p1/estimates': (_) => {
    'items': [
      {'id': 'e1', 'createdAt': '2026-10-30T09:00:00Z', 'items': <Object>[], 'result': <String, Object>{}},
    ],
  },
  'POST /v1/projects/p1/quotes': (_) => {'id': 'q1', 'status': 'draft'},
};

Future<FakeApi> _pump(WidgetTester t, {UserRole role = UserRole.contractor, Map<String, dynamic>? project}) async {
  await t.binding.setSurfaceSize(const Size(500, 1000));
  final api = await bootWithFakeApi(_routes(project: project), role: role);
  await t.pumpWidget(
    BlocProvider.value(
      value: getIt<SessionCubit>(),
      child: AppUiScope(
        builder: (_, theme) => MaterialApp(
          theme: theme,
          home: const ProjectDetailScreen(projectId: 'p1', title: 'Sơn phòng ngủ'),
        ),
      ),
    ),
  );
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  return api;
}

void main() {
  testWidgets('UI [1]: chữ Khu vực nằm giữa tab', (t) async {
    await _pump(t);
    final label = find.text('Khu vực');
    final tab = find.ancestor(of: label, matching: find.byType(Tab));
    final labelRect = t.getRect(label);
    final tabRect = t.getRect(tab);
    expect((labelRect.left - tabRect.left - (tabRect.right - labelRect.right)).abs(), lessThanOrEqualTo(1));
    await getIt<SessionCubit>().close();
  });

  testWidgets('thợ: đầu trang kiểu app cũ, tab Tổng quan có khách; menu + → Báo giá mới lập từ dự toán mới nhất', (
    t,
  ) async {
    final api = await _pump(t);
    expect(find.text('Sơn phòng ngủ'), findsOneWidget);
    expect(find.byKey(const Key('detail-status')), findsOneWidget);
    for (final tab in ['Tổng quan', 'Khu vực', 'Dự toán', 'Báo giá']) {
      expect(find.text(tab), findsWidgets);
    }
    expect(find.text('Nguyễn Văn Anh'), findsOneWidget);
    expect(find.text('0912 345 678'), findsOneWidget);
    expect(find.text('Chờ khách nhận lời mời'), findsOneWidget);
    expect(find.byKey(const Key('overview-chat')), findsOneWidget);

    await t.tap(find.byKey(const Key('detail-add')));
    await t.pumpAndSettle();
    expect(find.text('Dự toán mới'), findsOneWidget);
    expect(find.text('Phát sinh mới'), findsOneWidget);
    await t.tap(find.text('Báo giá mới'));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(api.writes, ['POST /v1/projects/p1/quotes']);
    await getIt<SessionCubit>().close(); // huỷ hẹn giờ hết phiên
  });

  testWidgets('khách: không có nút +, có tab Đề xuất, thẻ Thợ phụ trách', (t) async {
    await _pump(t, role: UserRole.client, project: {..._project, 'clientUid': 'kh1'});
    expect(find.byKey(const Key('detail-add')), findsNothing);
    expect(find.text('Đề xuất'), findsOneWidget);
    expect(find.text('Thợ phụ trách'), findsOneWidget);
    expect(find.byKey(const Key('overview-chat')), findsOneWidget);
    await getIt<SessionCubit>().close();
  });
}
