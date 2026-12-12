import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/auth/firebase_auth_service.dart';
import '../../../core/config/app_config.dart';
import '../../../core/di/injector.dart';
import '../../../core/network/api_client.dart';
import '../../../core/session/session_cubit.dart';
import 'dev_login_screen.dart';

typedef Json = Map<String, dynamic>;

/// Màn đăng nhập theo chế độ của gateway (/v1/auth/config):
/// - dev: đăng nhập ảo (chọn vai trò, không cần Firebase).
/// - firebase: email/mật khẩu hoặc SĐT + OTP; nút "Đăng nhập ảo (test)" chỉ khi gateway bật ALLOW_DEV_LOGIN.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _api = getIt<ApiClient>();
  String _mode = AppConfig.authMode;
  bool _allowDev = AppConfig.authMode == 'dev';
  bool _showDev = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadConfig();
  }

  Future<void> _loadConfig() async {
    final r = await _api.get('/v1/auth/config', (j) => j as Json);
    if (!mounted) return;
    r.when(
      ok: (c) => setState(() {
        _mode = c['mode'] as String;
        _allowDev = c['allowDevLogin'] as bool;
        if (_mode != AppConfig.authMode) {
          _error = 'App đang chạy AUTH_MODE=${AppConfig.authMode} nhưng gateway là $_mode: chạy lại scripts/dev.ps1 -Auth $_mode';
        }
      }),
      err: (e) => setState(() => _error = 'Không gọi được gateway: ${e.message}'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final firebase = _mode == 'firebase' && AppConfig.authMode == 'firebase';
    if (!firebase || _showDev) {
      return DevLoginScreen(
        banner: _error ?? (_mode == 'firebase' ? 'Đăng nhập ảo (test) — gateway đang bật ALLOW_DEV_LOGIN' : null),
        onBack: firebase ? () => setState(() => _showDev = false) : null,
        enabled: _allowDev,
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Handoff · đăng nhập')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: ListView(padding: const EdgeInsets.all(24), shrinkWrap: true, children: [
            if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
            const _FirebaseLogin(),
            if (_allowDev)
              TextButton(onPressed: () => setState(() => _showDev = true), child: const Text('Đăng nhập ảo (test)')),
          ]),
        ),
      ),
    );
  }
}

class _FirebaseLogin extends StatefulWidget {
  const _FirebaseLogin();
  @override
  State<_FirebaseLogin> createState() => _FirebaseLoginState();
}

class _FirebaseLoginState extends State<_FirebaseLogin> {
  final _fb = getIt<FirebaseAuthService>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _phone = TextEditingController(text: '+84');
  final _code = TextEditingController();
  Future<void> Function(String)? _confirm;
  bool _usePhone = true;
  bool _busy = false;
  String? _msg;

  Future<void> _run(Future<void> Function() step) async {
    setState(() => (_busy = true, _msg = null));
    try {
      await step();
    } on FirebaseAuthException catch (e) {
      _msg = _vi(e);
    } on Exception catch (e) {
      _msg = '$e';
    }
    if (mounted) setState(() => _busy = false);
  }

  static String _vi(FirebaseAuthException e) => switch (e.code) {
        'invalid-credential' || 'wrong-password' || 'user-not-found' => 'Sai email hoặc mật khẩu',
        'email-already-in-use' => 'Email đã có tài khoản: bấm Đăng nhập',
        'weak-password' => 'Mật khẩu quá yếu (≥ 6 ký tự)',
        'invalid-phone-number' => 'Số điện thoại không hợp lệ (dạng +849…)',
        'invalid-verification-code' => 'Mã OTP sai',
        'too-many-requests' => 'Thử quá nhiều lần, đợi một lúc',
        _ => '${e.code}: ${e.message}',
      };

  /// Sau khi Firebase đăng nhập: hỏi gateway vai trò; chưa có thì chọn 1 lần.
  Future<void> _afterSignIn() async {
    final api = getIt<ApiClient>();
    final me = await api.get('/v1/me', (j) => j as Json);
    final j = me.when(ok: (v) => v, err: (e) => throw Exception(e.message));
    var role = j['role'] as String?;
    if (role == null) {
      if (!mounted) return;
      role = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => SimpleDialog(title: const Text('Bạn là…'), children: [
          SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'contractor'), child: const Text('Thợ (lập báo giá, thi công)')),
          SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'client'), child: const Text('Chủ nhà (nhận lời mời, duyệt)')),
        ]),
      );
      if (role == null) return;
      final reg = await api.post('/v1/auth/register', {'role': role}, (j) => j as Json);
      reg.when(ok: (_) {}, err: (e) => throw Exception(e.message));
    }
    if (!mounted) return;
    await context.read<SessionCubit>().signIn(SessionUser(
          uid: j['uid'] as String,
          role: UserRole.values.byName(role),
          phone: j['phone'] as String?,
          email: j['email'] as String?,
          dev: false,
        ));
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('Số điện thoại'), icon: Icon(Icons.sms_outlined)),
            ButtonSegment(value: false, label: Text('Email'), icon: Icon(Icons.mail_outline)),
          ],
          selected: {_usePhone},
          onSelectionChanged: (s) => setState(() => _usePhone = s.first),
        ),
        const SizedBox(height: 12),
        if (_usePhone) ...[
          TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'SĐT (+84…)')),
          if (_confirm == null)
            FilledButton(
              onPressed: _busy ? null : () => _run(() async => _confirm = await _fb.startPhone(_phone.text.trim())),
              child: const Text('Gửi mã OTP'),
            )
          else ...[
            TextField(controller: _code, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Mã OTP')),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                        await _confirm!(_code.text.trim());
                        await _afterSignIn();
                      }),
              child: const Text('Xác nhận'),
            ),
          ],
        ] else ...[
          TextField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email')),
          TextField(controller: _password, obscureText: true, decoration: const InputDecoration(labelText: 'Mật khẩu')),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: FilledButton(
                onPressed: _busy
                    ? null
                    : () => _run(() async {
                          await _fb.signInEmail(_email.text.trim(), _password.text);
                          await _afterSignIn();
                        }),
                child: const Text('Đăng nhập'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: _busy
                    ? null
                    : () => _run(() async {
                          await _fb.signUpEmail(_email.text.trim(), _password.text);
                          _msg = 'Đã tạo tài khoản, đã gửi thư xác thực. Khách cần xác thực email để thấy lời mời.';
                          await _afterSignIn();
                        }),
                child: const Text('Tạo tài khoản'),
              ),
            ),
          ]),
        ],
        if (_msg != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_msg!)),
      ]);
}
