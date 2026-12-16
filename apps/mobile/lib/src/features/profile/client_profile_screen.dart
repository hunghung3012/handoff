import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../common/common.dart';
import '../../core/di/injector.dart';
import '../../core/maps/maps.dart';
import '../../core/result/result.dart';
import 'profile_screen.dart' show ProfileRepository;

/// Hồ sơ của khách (khách tự sửa tên thật, địa chỉ). Thợ đặt tên riêng trong danh bạ của họ;
/// tên này hiện kèm cho thợ và in lên báo giá / hợp đồng. SĐT đăng nhập đã xác thực OTP nên chỉ xem.
class ClientProfileScreen extends StatefulWidget {
  const ClientProfileScreen({super.key, this.repo});
  final ProfileRepository? repo;

  @override
  State<ClientProfileScreen> createState() => _ClientProfileScreenState();
}

class _ClientProfileScreenState extends State<ClientProfileScreen> {
  late final _repo = widget.repo ?? getIt<ProfileRepository>();
  final _name = TextEditingController();
  final _address = TextEditingController();
  String? _phone;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _repo.clientProfile().then((r) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (r case Ok(:final value)) {
          _name.text = (value['displayName'] as String?) ?? '';
          _address.text = (value['address'] as String?) ?? '';
          _phone = value['phone'] as String?;
        }
      });
      if (r case Err(:final error)) context.toast(error.message);
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) return context.toast('Nhập tên của anh/chị');
    setState(() => _saving = true);
    final r = await _repo.saveClientProfile(displayName: _name.text.trim(), address: _address.text.trim());
    if (!mounted) return;
    setState(() => _saving = false);
    context.toast(r.when(ok: (_) => 'Đã lưu hồ sơ', err: (e) => e.message));
  }

  @override
  Widget build(BuildContext context) => _loading
      ? const Center(child: CircularProgressIndicator())
      : ListView(
          padding: EdgeInsets.all(UIConst.horizontalPadding.w),
          children: [
            const AppText('Tên của anh/chị', fontWeight: FontWeight.w600, textAlign: TextAlign.left),
            SizedBox(height: 8.h),
            AppTextField(
              key: const Key('self-name'),
              controller: _name,
              hintText: 'Họ và tên',
              borderRadius: BorderRadius.circular(8.r),
            ),
            SizedBox(height: 16.h),
            const AppText('Địa chỉ', fontWeight: FontWeight.w600, textAlign: TextAlign.left),
            SizedBox(height: 8.h),
            AppTextField(
              key: const Key('self-address'),
              controller: _address,
              hintText: 'Địa chỉ liên hệ',
              borderRadius: BorderRadius.circular(8.r),
              suffix: Padding(
                padding: EdgeInsets.only(right: 8.w),
                child: Icon(Icons.location_on_outlined, color: ColorName.gray99, size: 20.sp),
              ),
              onSuffixPressed: () async {
                final p = await pickLocation(context, title: 'Địa chỉ');
                if (p != null) setState(() => _address.text = p.addressText);
              },
            ),
            SizedBox(height: 16.h),
            DetailRow(
              icon: Icons.phone_outlined,
              label: _phone == null ? 'Chưa có SĐT' : '${displayPhone(_phone)} (đăng nhập, không đổi ở đây)',
            ),
            SizedBox(height: 24.h),
            AppText(
              'Thợ có thể lưu anh/chị bằng tên khác trong danh bạ của họ; tên ở đây là tên in lên báo giá và hợp đồng.',
              fontSize: 12,
              textColor: ColorName.gray99,
              textAlign: TextAlign.left,
              maxLines: 3,
            ),
            SizedBox(height: 16.h),
            AppButton(key: const Key('self-save'), title: 'Lưu', isLoading: _saving, onPressed: _saving ? null : _save),
          ],
        );
}
