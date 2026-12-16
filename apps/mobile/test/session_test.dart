import 'dart:convert';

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

  group('phiên hết hạn sau maxAge', () {
    final t0 = DateTime.utc(2026, 12, 16, 8);
    const u = SessionUser(uid: 'tho1', role: UserRole.contractor, dev: false);

    test('mở lại app trong 10 giờ: còn phiên; quá 10 giờ: xoá phiên + gọi onExpire', () async {
      final store = MemoryStore();
      await SessionCubit(store, now: () => t0).signIn(u);
      expect(SessionCubit(store, now: () => t0.add(const Duration(hours: 9, minutes: 59))).state.user?.uid, 'tho1');

      var expired = 0;
      final late = SessionCubit(store, now: () => t0.add(const Duration(hours: 10)), onExpire: () async => expired++);
      expect(late.state.user, isNull);
      await Future<void>.delayed(Duration.zero);
      expect(expired, 1);
      expect(store.read('session_user'), isNull);
    });

    test('phiên lưu từ bản cũ (không có giờ đăng nhập) bị coi là hết hạn', () async {
      final store = MemoryStore();
      await store.write('session_user', jsonEncode({'uid': 'tho1', 'role': 'contractor', 'dev': true}));
      expect(SessionCubit(store).state.user, isNull);
    });

    test('đang mở app thì tự đăng xuất đúng lúc hết hạn', () async {
      var expired = 0;
      final c = SessionCubit(MemoryStore(), maxAge: const Duration(milliseconds: 80), onExpire: () async => expired++);
      await c.signIn(u);
      expect(c.expiresAt, isNotNull);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(c.state.user, isNotNull);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(c.state.user, isNull);
      expect(expired, 1);
    });
  });
}
