import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/core/di/injector.dart';
import 'package:handoff_mobile/src/core/session/session_cubit.dart';
import 'package:handoff_mobile/src/features/rooms/presentation/rooms_tab.dart';

import 'helpers/fake_api.dart';
import 'helpers/ui.dart';

void main() {
  testWidgets('UI [1]: khoảng cách giữa loại và tên khu vực', (t) async {
    await t.binding.setSurfaceSize(const Size(400, 800));
    await bootWithFakeApi({
      'GET /v1/projects/p1/rooms': (_) => {'items': []},
      'GET /v1/projects/p1/photos?kind=measure': (_) => {'items': []},
      'GET /v1/projects/p1/room-conditions': (_) => {'items': []},
    }, signIn: false);
    await t.pumpWidget(uiApp(const RoomsTab(projectId: 'p1', canEdit: true)));
    await t.pumpAndSettle();
    await t.tap(find.text('Thêm khu vực').first);
    await t.pumpAndSettle();
    final kind = find.byWidgetPredicate((w) => w is InputDecorator && w.decoration.labelText == 'Loại khu vực');
    final name = find.byWidgetPredicate((w) => w is InputDecorator && w.decoration.labelText == 'Tên khu vực');
    expect(t.getRect(name).top - t.getRect(kind).bottom, greaterThanOrEqualTo(10));
    await getIt<SessionCubit>().close();
  });

  testWidgets('UI [2]: tình trạng tường và hàng nút thẳng lề thẻ', (t) async {
    await t.binding.setSurfaceSize(const Size(1000, 760));
    await bootWithFakeApi({
      'GET /v1/projects/p1/rooms': (_) => {
        'items': [
          {
            'id': 'r1', 'name': 'Phòng khách', 'kind': 'living',
            'measurement': {
              'id': 'm1', 'status': 'confirmed', 'source': 'manual',
              'lengthM': '5', 'widthM': '4', 'heightM': '3',
            },
          },
        ],
      },
      'GET /v1/projects/p1/photos?kind=measure': (_) => {'items': []},
      'GET /v1/projects/p1/room-conditions': (_) => {'items': []},
    }, signIn: false);
    await t.pumpWidget(uiApp(const RoomsTab(projectId: 'p1', canEdit: true)));
    await t.pumpAndSettle();
    final icon = t.getRect(find.byIcon(Icons.photo_camera_outlined));
    final confirmed = t.getRect(find.text('Đã xác nhận: 5 × 4 × 3 m'));
    final card = t.getRect(find.byType(Card));
    final capture = t.getRect(find.text('+ Chụp tình trạng tường'));
    expect((icon.left - confirmed.left).abs(), lessThanOrEqualTo(6));
    expect((capture.right - (card.right - 24)).abs(), lessThanOrEqualTo(4));
    await getIt<SessionCubit>().close();
  });

  testWidgets('thẻ khu vực chỉ hiện ảnh đo (measure), không lẫn ảnh tình trạng tường / xem trước', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 900));
    final api = await bootWithFakeApi({
      'GET /v1/projects/p1/rooms': (_) => {
            'items': [
              {'id': 'r1', 'name': 'Phòng khách', 'kind': 'living'},
              {'id': 'r2', 'name': 'Phòng ngủ', 'kind': 'bedroom'},
            ],
          },
      // Chỉ trả khi app hỏi đúng kind=measure; gateway lẫn ảnh khác vào thì app vẫn lọc.
      'GET /v1/projects/p1/photos?kind=measure': (_) => {
            'items': [
              {'id': 'm1', 'kind': 'measure', 'thumbUrl': 'https://x/m1.jpg', 'roomId': 'r1'},
              {'id': 's1', 'kind': 'survey', 'thumbUrl': 'https://x/s1.jpg', 'roomId': 'r2'},
            ],
          },
    }, signIn: false);
    await t.pumpWidget(uiApp(const RoomsTab(projectId: 'p1', canEdit: true)));
    await t.pumpAndSettle();
    final urls = t.widgetList<Image>(find.byType(Image)).map((i) => (i.image as NetworkImage).url).toList();
    expect(urls, ['https://x/m1.jpg']);
    // Xem trước vật liệu chỉ có ở khu vực có ảnh đo.
    expect(find.byKey(const Key('preview-r1')), findsOneWidget);
    expect(find.byKey(const Key('preview-r2')), findsNothing);
    expect(api.writes, isEmpty);
    await getIt<SessionCubit>().close();
  });
}
