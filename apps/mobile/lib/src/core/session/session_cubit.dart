import 'dart:async';
import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../storage/key_value_store.dart';

enum UserRole { contractor, client }

class SessionUser extends Equatable {
  const SessionUser({required this.uid, required this.role, this.phone, this.email, this.dev = true, this.signedInAt});

  final String uid;
  final UserRole role;
  final String? phone;
  final String? email;

  /// true: đăng nhập ảo (header X-Dev-User). false: Firebase (Bearer ID token).
  final bool dev;

  /// Lúc đăng nhập (SessionCubit ghi khi signIn). Phiên hết hạn sau [SessionCubit.maxAge].
  final DateTime? signedInAt;

  SessionUser stamped(DateTime at) =>
      SessionUser(uid: uid, role: role, phone: phone, email: email, dev: dev, signedInAt: at);

  /// Header dev cho gateway: uid:role[:phone][:email]
  String get devHeader => [uid, role.name, if (phone != null) phone, if (email != null) email].join(':');

  Map<String, dynamic> toJson() => {
        'uid': uid,
        'role': role.name,
        'phone': phone,
        'email': email,
        'dev': dev,
        'signedInAt': signedInAt?.toUtc().toIso8601String(),
      };

  factory SessionUser.fromJson(Map<String, dynamic> j) => SessionUser(
        uid: j['uid'] as String,
        role: UserRole.values.byName(j['role'] as String),
        phone: j['phone'] as String?,
        email: j['email'] as String?,
        dev: j['dev'] as bool? ?? true,
        signedInAt: DateTime.tryParse(j['signedInAt'] as String? ?? ''),
      );

  @override
  List<Object?> get props => [uid, role, phone, email, dev, signedInAt];
}

class SessionState extends Equatable {
  const SessionState(this.user);
  final SessionUser? user;
  @override
  List<Object?> get props => [user];
}

/// Phiên đăng nhập (ảo hoặc Firebase), lưu trong máy, hết hạn sau [maxAge] kể từ lúc đăng nhập
/// (mặc định 10 giờ, --dart-define SESSION_HOURS). Hết hạn → gọi [onExpire] (vd. đăng xuất Firebase) rồi về màn đăng nhập.
/// Gateway cũng chặn ID token có auth_time quá SESSION_MAX_HOURS (shared/token-verifier.ts).
class SessionCubit extends Cubit<SessionState> {
  SessionCubit(
    this._store, {
    this.maxAge = const Duration(hours: 10),
    DateTime Function()? now,
    this.onExpire,
  })  : _now = now ?? DateTime.now,
        super(const SessionState(null)) {
    final saved = _load(_store);
    if (saved == null) return;
    if (_expired(saved)) {
      // Phiên cũ (quá hạn hoặc lưu từ bản chưa có giờ đăng nhập): xoá, bắt đăng nhập lại.
      unawaited(_expire());
    } else {
      emit(SessionState(saved));
      _schedule(saved);
    }
  }

  static const _key = 'session_user';
  final KeyValueStore _store;
  final Duration maxAge;
  final DateTime Function() _now;

  /// Gọi khi phiên hết hạn, trước khi xoá phiên (vd. FirebaseAuth.signOut).
  final Future<void> Function()? onExpire;
  Timer? _timer;

  static SessionUser? _load(KeyValueStore s) {
    final raw = s.read(_key);
    return raw == null ? null : SessionUser.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  /// Lúc phiên hết hạn (null nếu chưa đăng nhập).
  DateTime? get expiresAt => state.user?.signedInAt?.add(maxAge);

  bool _expired(SessionUser u) => u.signedInAt == null || !_now().isBefore(u.signedInAt!.add(maxAge));

  void _schedule(SessionUser u) {
    _timer?.cancel();
    _timer = Timer(u.signedInAt!.add(maxAge).difference(_now()), _expire);
  }

  Future<void> _expire() async {
    try {
      await onExpire?.call();
    } finally {
      await signOut();
    }
  }

  Future<void> signIn(SessionUser user) async {
    final u = user.stamped(_now());
    await _store.write(_key, jsonEncode(u.toJson()));
    emit(SessionState(u));
    _schedule(u);
  }

  Future<void> signOut() async {
    _timer?.cancel();
    await _store.remove(_key);
    emit(const SessionState(null));
  }

  @override
  Future<void> close() {
    _timer?.cancel();
    return super.close();
  }
}
