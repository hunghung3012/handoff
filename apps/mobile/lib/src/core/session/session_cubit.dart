import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../storage/key_value_store.dart';

enum UserRole { contractor, client }

class SessionUser extends Equatable {
  const SessionUser({required this.uid, required this.role, this.phone, this.email});

  final String uid;
  final UserRole role;
  final String? phone;
  final String? email;

  /// Header dev cho gateway: uid:role[:phone][:email]
  String get devHeader => [uid, role.name, if (phone != null) phone, if (email != null) email].join(':');

  Map<String, dynamic> toJson() => {'uid': uid, 'role': role.name, 'phone': phone, 'email': email};

  factory SessionUser.fromJson(Map<String, dynamic> j) => SessionUser(
        uid: j['uid'] as String,
        role: UserRole.values.byName(j['role'] as String),
        phone: j['phone'] as String?,
        email: j['email'] as String?,
      );

  @override
  List<Object?> get props => [uid, role, phone, email];
}

class SessionState extends Equatable {
  const SessionState(this.user);
  final SessionUser? user;
  @override
  List<Object?> get props => [user];
}

/// Phiên đăng nhập. Dev: người dùng tự chọn vai trò. Sau này thay bằng Firebase Auth.
class SessionCubit extends Cubit<SessionState> {
  SessionCubit(this._store) : super(SessionState(_load(_store)));

  static const _key = 'session_user';
  final KeyValueStore _store;

  static SessionUser? _load(KeyValueStore s) {
    final raw = s.read(_key);
    return raw == null ? null : SessionUser.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  Future<void> signIn(SessionUser user) async {
    await _store.write(_key, jsonEncode(user.toJson()));
    emit(SessionState(user));
  }

  Future<void> signOut() async {
    await _store.remove(_key);
    emit(const SessionState(null));
  }
}
