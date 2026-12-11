import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/session/session_cubit.dart';

/// Đăng nhập DEV: chọn vai trò, không cần Firebase. Thay bằng Firebase Auth ở A1/A4.
class DevLoginScreen extends StatefulWidget {
  const DevLoginScreen({super.key});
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
        appBar: AppBar(title: const Text('Handoff · đăng nhập dev')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ListView(padding: const EdgeInsets.all(24), shrinkWrap: true, children: [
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
                TextField(controller: _phone, decoration: const InputDecoration(labelText: 'SĐT (coi như đã OTP)')),
                TextField(controller: _email, decoration: const InputDecoration(labelText: 'Email (coi như đã xác thực)')),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => context.read<SessionCubit>().signIn(SessionUser(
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
