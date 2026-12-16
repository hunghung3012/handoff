import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/features/invites/presentation/invites_screen.dart';

import 'helpers/fake_api.dart';
import 'helpers/ui.dart';

void main() {
  testWidgets('khách: thẻ lời mời kiểu app cũ, Chấp nhận gọi gateway', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1000));
    var accepted = false;
    final api = await bootWithFakeApi({
      'GET /v1/invites/mine': (_) => {
            'items': accepted
                ? <Object>[]
                : [
                    {'id': 'i1', 'status': 'pending', 'project': {'name': 'Sơn phòng ngủ', 'address': 'Cầu Giấy'}},
                  ],
          },
      'POST /v1/invites/i1/accept': (_) {
        accepted = true;
        return null;
      },
    }, signIn: false);
    await t.pumpWidget(uiApp(const InvitesScreen()));
    await t.pumpAndSettle();
    expect(find.text('Sơn phòng ngủ'), findsOneWidget);
    await t.tap(find.byKey(const Key('accept-i1')));
    await t.pumpAndSettle();
    expect(api.writes, ['POST /v1/invites/i1/accept']);
    expect(find.text('Không có lời mời'), findsOneWidget);
  });
}
