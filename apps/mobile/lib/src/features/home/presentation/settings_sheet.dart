import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../common/common.dart';
import '../../../core/auth/firebase_auth_service.dart';
import '../../../core/di/injector.dart';
import '../../../core/result/result.dart';
import '../../../core/session/session_cubit.dart';
import '../../admin/admin_prices_screen.dart';
import '../../profile/client_profile_screen.dart';
import '../../profile/profile_screen.dart';

/// Nút ⚙ trên header (app cũ để TODO): tài khoản, hồ sơ thợ, nạp công bố giá (quản trị), đăng xuất.
class SettingsSheet extends StatefulWidget {
  const SettingsSheet({super.key});

  static Future<void> show(BuildContext context) =>
      AppBottomSheet.show<void>(context, builder: (_) => const SettingsSheet());

  @override
  State<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<SettingsSheet> {
  /// J1: gateway quyết định ai là quản trị.
  bool _admin = false;

  @override
  void initState() {
    super.initState();
    if (getIt.isRegistered<AdminRepository>()) {
      getIt<AdminRepository>().isAdmin().then((r) {
        if (mounted && r is Ok<bool> && r.value) setState(() => _admin = true);
      });
    }
  }

  Widget _row(IconData icon, String title, VoidCallback onTap, {Key? key, Color? color}) => ListTile(
    key: key,
    leading: Icon(icon, color: color ?? ColorName.gray55),
    title: AppText(
      title,
      fontSize: 16,
      fontWeight: FontWeight.w500,
      textColor: color ?? ColorName.black33,
      textAlign: TextAlign.left,
    ),
    trailing: Icon(Icons.chevron_right_rounded, color: ColorName.grayAA, size: 22.w),
    onTap: onTap,
  );

  @override
  Widget build(BuildContext context) {
    final user = context.watch<SessionCubit>().state.user!;
    final isContractor = user.role == UserRole.contractor;
    final nav = Navigator.of(context);
    return AppBottomSheet(
      title: 'Cài đặt',
      child: ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(20.w, 16.h, 20.w, 8.h),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: ColorName.primary.withValues(alpha: 0.1),
                  child: Icon(
                    isContractor ? Icons.engineering_outlined : Icons.person_outline_rounded,
                    color: ColorName.primary,
                  ),
                ),
                SizedBox(width: 12.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppText(
                        isContractor ? 'Tài khoản thợ' : 'Tài khoản khách',
                        fontWeight: FontWeight.w700,
                        textAlign: TextAlign.left,
                      ),
                      SizedBox(height: 4.h),
                      AppText(
                        '${user.phone ?? user.email ?? user.uid}${user.dev ? ' (đăng nhập ảo)' : ''}',
                        fontSize: 13,
                        textColor: ColorName.gray77,
                        textAlign: TextAlign.left,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (isContractor)
            _row(Icons.badge_outlined, 'Hồ sơ thợ', () {
              nav.pop();
              pushWithHeader<void>(nav.context, 'Hồ sơ thợ', const ProfileScreen());
            }, key: const Key('open-profile')),
          if (!isContractor)
          _row(Icons.badge_outlined, 'Hồ sơ của tôi', () {
            nav.pop();
            pushWithHeader<void>(nav.context, 'Hồ sơ của tôi', const ClientProfileScreen());
          }, key: const Key('open-client-profile')),
        if (_admin)
            _row(Icons.admin_panel_settings_outlined, 'Nạp công bố giá', () {
              nav.pop();
              nav.push(MaterialPageRoute<void>(builder: (_) => const AdminPricesScreen()));
            }),
          _row(
            Icons.logout_rounded,
            'Đăng xuất',
            () async {
              final session = context.read<SessionCubit>();
              nav.pop();
              if (!user.dev) await getIt<FirebaseAuthService>().signOut();
              await session.signOut();
            },
            key: const Key('sign-out'),
            color: Colors.red,
          ),
        ],
      ),
    );
  }
}
