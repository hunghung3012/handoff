import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/common/utils/money.dart';

void main() {
  test('hiển thị tiền VND có dấu chấm ngăn cách', () {
    expect(vnd(4848133), '4.848.133 đ');
    expect(vndRange({'min': 1000, 'median': 2000, 'max': 3000}), '2.000 đ  (1.000 đ – 3.000 đ)');
  });
}
