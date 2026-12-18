import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../common/constants/ui_const.dart';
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

/// Chọn vai trước rồi hiện cách đăng nhập hợp lệ (gateway cũng kiểm):
/// Thợ = Google hoặc SĐT + OTP; Chủ nhà = chỉ SĐT + OTP (lời mời khớp theo SĐT đã xác thực).
class _FirebaseLoginState extends State<_FirebaseLogin> {
  final _fb = getIt<FirebaseAuthService>();
  final _phone = TextEditingController(text: '+84');
  final _code = TextEditingController();
  Future<void> Function(String)? _confirm;
  UserRole _role = UserRole.contractor;
  bool _busy = false;
  String? _msg;

  Future<void> _run(Future<void> Function() step) async {
    setState(() => (_busy = true, _msg = null));
    try {
      await step();
    } on FirebaseAuthException catch (e) {
      _msg = _vi(e);
    } on Exception catch (e) {
      _msg = '$e'.replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _busy = false);
  }

  static String _vi(FirebaseAuthException e) => switch (e.code) {
        'invalid-phone-number' => 'Số điện thoại không hợp lệ (dạng +849…)',
        'invalid-verification-code' => 'Mã OTP sai',
        'too-many-requests' => 'Thử quá nhiều lần, đợi một lúc',
        'popup-closed-by-user' || 'cancelled-popup-request' => 'Đã đóng cửa sổ Google',
        'popup-blocked' => 'Trình duyệt chặn cửa sổ Google: cho phép popup với localhost',
        _ => '${e.code}: ${e.message}',
      };

  /// Sau khi Firebase đăng nhập: lần đầu thì đăng ký đúng vai đã chọn; đã có vai khác thì báo.
  Future<void> _afterSignIn() async {
    final api = getIt<ApiClient>();
    final me = (await api.get('/v1/me', (j) => j as Json)).when(ok: (v) => v, err: (e) => throw Exception(e.message));
    final role = me['role'] as String?;
    if (role == null) {
      final reg = await api.post('/v1/auth/register', {'role': _role.name}, (j) => j as Json);
      final err = reg.when(ok: (_) => null, err: (e) => e.message);
      if (err != null) {
        // Sai cách đăng nhập cho vai này (vd. chủ nhà dùng Google): đăng xuất để chọn lại.
        await _fb.signOut();
        throw Exception(err);
      }
    } else if (role != _role.name) {
      await _fb.signOut();
      throw Exception('Tài khoản này đã đăng ký là ${role == 'contractor' ? 'thợ' : 'chủ nhà'}: chọn đúng vai');
    }
    if (!mounted) return;
    await context.read<SessionCubit>().signIn(SessionUser(
          uid: me['uid'] as String,
          role: _role,
          phone: me['phone'] as String?,
          email: me['email'] as String?,
          dev: false,
        ));
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SegmentedButton<UserRole>(
          segments: const [
            ButtonSegment(value: UserRole.contractor, label: Text('Thợ'), icon: Icon(Icons.handyman)),
            ButtonSegment(value: UserRole.client, label: Text('Chủ nhà'), icon: Icon(Icons.home_outlined)),
          ],
          selected: {_role},
          onSelectionChanged: (s) => setState(() => (_role = s.first, _confirm = null, _msg = null)),
        ),
        const SizedBox(height: 16),
        if (_role == UserRole.contractor) ...[
          FilledButton.icon(
            onPressed: _busy
                ? null
                : () => _run(() async {
                      await _fb.signInGoogle();
                      await _afterSignIn();
                    }),
            icon: const Icon(Icons.account_circle_outlined),
            label: const Text('Đăng nhập bằng Google'),
          ),
          const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('hoặc số điện thoại', textAlign: TextAlign.center)),
        ],
        TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'SĐT (+84…)')),
        if (_confirm == null)
          OutlinedButton(
            onPressed: _busy ? null : () => _run(() async => _confirm = await _fb.startPhone(_phone.text.trim())),
            child: const Text('Gửi mã OTP'),
          )
        else ...[
          const SizedBox(height: UIConst.fieldGap),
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
        if (_msg != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_msg!)),
      ]);
}
