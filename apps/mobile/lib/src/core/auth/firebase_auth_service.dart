import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// A1, A4: đăng nhập thật bằng Firebase Auth (email/mật khẩu, SĐT + OTP).
/// Gateway kiểm ID token; vai trò lấy từ gateway (/v1/me), không lưu trong token.
class FirebaseAuthService {
  FirebaseAuth get _auth => FirebaseAuth.instance;

  User? get currentUser => _auth.currentUser;

  Future<String?> idToken() async => _auth.currentUser?.getIdToken();

  /// Thợ: đăng nhập Google. Web: popup; Android/iOS: signInWithProvider (không cần plugin google_sign_in).
  Future<void> signInGoogle() async {
    final provider = GoogleAuthProvider()..setCustomParameters({'prompt': 'select_account'});
    if (kIsWeb) {
      await _auth.signInWithPopup(provider);
    } else {
      await _auth.signInWithProvider(provider);
    }
  }

  /// Email/mật khẩu: giữ cho admin/test, UI đăng nhập không dùng (thợ dùng Google, khách dùng SĐT).
  Future<void> signInEmail(String email, String password) =>
      _auth.signInWithEmailAndPassword(email: email, password: password);

  /// Tạo tài khoản + gửi thư xác thực. Email chỉ khớp lời mời sau khi đã xác thực (ADR-0003).
  Future<void> signUpEmail(String email, String password) async {
    final c = await _auth.createUserWithEmailAndPassword(email: email, password: password);
    await c.user?.sendEmailVerification();
  }

  /// Bước 1 OTP. Web: reCAPTCHA vô hình của Firebase. Android/iOS: verifyPhoneNumber.
  /// Trả hàm xác nhận mã OTP (bước 2).
  Future<Future<void> Function(String code)> startPhone(String phoneE164) async {
    if (kIsWeb) {
      final confirmation = await _auth.signInWithPhoneNumber(phoneE164);
      return (code) async => confirmation.confirm(code);
    }
    final verificationId = await _verifyId(phoneE164);
    return (code) async => _auth.signInWithCredential(
          PhoneAuthProvider.credential(verificationId: verificationId, smsCode: code),
        );
  }

  Future<String> _verifyId(String phone) {
    final done = Completer<String>();
    _auth.verifyPhoneNumber(
      phoneNumber: phone,
      verificationCompleted: (_) {},
      verificationFailed: (e) => done.isCompleted ? null : done.completeError(e),
      codeSent: (id, _) => done.isCompleted ? null : done.complete(id),
      codeAutoRetrievalTimeout: (_) {},
    );
    return done.future;
  }

  Future<void> signOut() => _auth.signOut();
}
