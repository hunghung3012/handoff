import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../common/common.dart';
import 'change_orders_repository.dart';

/// G4 [5]: mở ngay mã VietQR của đợt thu vừa xuất.
Future<void> showChangeOrderQr(BuildContext context, ChangeOrdersRepository repo, String requestId, int amountVnd) =>
    AppBottomSheet.show<void>(
      context,
      builder: (_) => AppBottomSheet(
        title: 'Mã QR chuyển khoản',
        child: SingleChildScrollView(
          padding: EdgeInsets.all(16.r),
          child: Column(
            children: [
              AppText(vnd(amountVnd), fontSize: 22, fontWeight: FontWeight.w700),
              SizedBox(height: 12.h),
              ChangeOrderQr(repo: repo, requestId: requestId),
            ],
          ),
        ),
      ),
    );

/// G4 [5]: dùng ảnh SVG từ gateway để giữ nguyên số tiền và mã thanh toán.
class ChangeOrderQr extends StatefulWidget {
  const ChangeOrderQr({super.key, required this.repo, required this.requestId});
  final ChangeOrdersRepository repo;
  final String requestId;

  @override
  State<ChangeOrderQr> createState() => _ChangeOrderQrState();
}

class _ChangeOrderQrState extends State<ChangeOrderQr> {
  late final _loader = AsyncLoader<Uint8List>(() => widget.repo.qrSvg(widget.requestId));

  @override
  void initState() {
    super.initState();
    _loader.load();
  }

  @override
  void dispose() {
    _loader.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
    child: SizedBox.square(
      dimension: 240.r,
      child: ValueListenableBuilder(
        valueListenable: _loader,
        builder: (_, state, _) {
          if (state.error case final error?) return ErrorState(message: error.message, onRetry: _loader.load);
          if (state.data case final bytes?) {
            return SvgPicture.memory(
              bytes,
              semanticsLabel: 'Mã VietQR',
              errorBuilder: (_, _, _) => ErrorState(message: 'Không đọc được mã QR', onRetry: _loader.load),
            );
          }
          return const Shimmer(child: Bone(height: double.infinity));
        },
      ),
    ),
  );
}
