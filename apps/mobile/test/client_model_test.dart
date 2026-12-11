import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/features/clients/domain/client.dart';

void main() {
  test('đọc JSON từ gateway', () {
    final c = Client.fromJson({'id': '1', 'name': 'An', 'phoneE164': '+84901234567', 'linkedUid': 'kh1'});
    expect(c.phone, '+84901234567');
    expect(c.hasAccount, isTrue);
  });
}
