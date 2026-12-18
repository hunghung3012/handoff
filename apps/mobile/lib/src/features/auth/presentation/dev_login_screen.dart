import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../common/constants/ui_const.dart';
import '../../../core/session/session_cubit.dart';

/// Đăng nhập ảo (dev/test): chọn vai trò, không cần Firebase. Gateway nhận khi AUTH_MODE=dev
/// hoặc ALLOW_DEV_LOGIN=true. Màn chính: LoginScreen.
class DevLoginScreen extends StatefulWidget {
  const DevLoginScreen({super.key, this.banner, this.onBack, this.enabled = true});
  final String? banner;
  final VoidCallback? onBack;
  final bool enabled;
  @override
  State<DevLoginScreen> createState() => _DevLoginScreenState();
}

class _DevLoginScreenState extends State<DevLoginScreen> {
  final _uid = TextEditingController(text: 'tho1');
  final _phone = TextEditingController(text: '0901234567');
  final _email = TextEditingController(text: 'an@example.com');
  UserRole _role = UserRole.contractor;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Handoff · đăng nhập ảo'),
          leading: widget.onBack == null ? null : BackButton(onPressed: widget.onBack),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ListView(padding: const EdgeInsets.all(24), shrinkWrap: true, children: [
              if (widget.banner != null)
                Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(widget.banner!, style: Theme.of(context).textTheme.bodySmall)),
              SegmentedButton<UserRole>(
                segments: const [
                  ButtonSegment(value: UserRole.contractor, label: Text('Thợ'), icon: Icon(Icons.handyman)),
                  ButtonSegment(value: UserRole.client, label: Text('Khách hàng'), icon: Icon(Icons.person)),
                ],
                selected: {_role},
                onSelectionChanged: (s) => setState(() {
                  _role = s.first;
                  _uid.text = _role == UserRole.contractor ? 'tho1' : 'kh1';
                }),
              ),
              const SizedBox(height: 16),
              TextField(controller: _uid, decoration: const InputDecoration(labelText: 'User ID')),
              if (_role == UserRole.client) ...[
                const SizedBox(height: UIConst.fieldGap),
                TextField(controller: _phone, decoration: const InputDecoration(labelText: 'SĐT (coi như đã OTP)')),
                const SizedBox(height: UIConst.fieldGap),
                TextField(controller: _email, decoration: const InputDecoration(labelText: 'Email (coi như đã xác thực)')),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: !widget.enabled ? null : () => context.read<SessionCubit>().signIn(SessionUser(
                      uid: _uid.text.trim(),
                      role: _role,
                      phone: _role == UserRole.client ? _phone.text.trim() : null,
                      email: _role == UserRole.client ? _email.text.trim() : null,
                    )),
                child: const Text('Vào'),
              ),
            ]),
          ),
        ),
      );
}
