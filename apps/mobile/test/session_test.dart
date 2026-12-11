import 'package:flutter_test/flutter_test.dart';
import 'package:handoff_mobile/src/core/session/session_cubit.dart';
import 'package:handoff_mobile/src/core/storage/key_value_store.dart';

class MemoryStore implements KeyValueStore {
  final _m = <String, String>{};
  @override
  String? read(String key) => _m[key];
  @override
  Future<void> write(String key, String value) async => _m[key] = value;
  @override
  Future<void> remove(String key) async => _m.remove(key);
}

void main() {
  test('dev header có SĐT/email cho khách', () {
    const u = SessionUser(uid: 'kh1', role: UserRole.client, phone: '0901234567', email: 'an@example.com');
    expect(u.devHeader, 'kh1:client:0901234567:an@example.com');
  });

  test('phiên được lưu và đọc lại', () async {
    final store = MemoryStore();
    await SessionCubit(store).signIn(const SessionUser(uid: 'tho1', role: UserRole.contractor));
    expect(SessionCubit(store).state.user?.uid, 'tho1');
  });
}
