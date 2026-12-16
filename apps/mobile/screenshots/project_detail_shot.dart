import 'package:flutter_test/flutter_test.dart';

import 'fake_api.dart';
import 'samples.dart';

void main() {
  testWidgets(
    'chi-tiet',
    (t) => shootApp(t, '04-chi-tiet-du-an', baseRoutes(), location: '/projects/p1?name=Dự án sơn phòng ngủ'),
  );
}
