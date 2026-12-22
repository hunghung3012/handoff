import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../common/common.dart';
import '../estimates/data/estimates_repository.dart' show Json;
import 'change_orders_repository.dart';
import 'payment_amount_field.dart';

/// G4 [7]: cho phép chuyển một phần ngay sau khi xuất, đổi mã khi nhận thêm tiền.
Future<void> showChangeOrderQr(
  BuildContext context,
  ChangeOrdersRepository repo,
  String requestId,
  int amountVnd,
  AsyncLoader<List<Json>> orders,
) => AppBottomSheet.show<void>(
  context,
  builder: (_) => AppBottomSheet(
    title: 'Mã QR chuyển khoản',
    child: SingleChildScrollView(
      padding: EdgeInsets.all(16.r),
      child: ValueListenableBuilder(
        valueListenable: orders,
        builder: (_, state, _) {
          final payment = state.data
              ?.map((order) => order['payment'])
              .whereType<Json>()
              .where((p) => p['requestId'] == requestId)
              .firstOrNull;
          if (payment?['status'] == 'paid') {
            return AppText('Đã thanh toán', textColor: Colors.green.shade900, fontWeight: FontWeight.w700);
          }
          final remaining = payment?['remainingVnd'] as int? ?? amountVnd;
          return ChangeOrderQr(key: ValueKey(remaining), repo: repo, requestId: requestId, remainingVnd: remaining);
        },
      ),
    ),
  ),
);

/// G4 [7]: dùng chung lựa chọn số tiền cho thẻ và hộp QR sau khi xuất.
class ChangeOrderQr extends StatefulWidget {
  const ChangeOrderQr({super.key, required this.repo, required this.requestId, required this.remainingVnd});
  final ChangeOrdersRepository repo;
  final String requestId;
  final int remainingVnd;

  @override
  State<ChangeOrderQr> createState() => _ChangeOrderQrState();
}

/// G4 [7]: gỡ mã cũ ngay khi nhập và chỉ tải mã mới sau khi ngừng gõ.
class _ChangeOrderQrState extends State<ChangeOrderQr> {
  Timer? _debounce;
  bool _full = true;
  int? _amount;

  void _changeAmount(bool full, int? amount) {
    _debounce?.cancel();
    setState(() {
      _full = full;
      _amount = null;
    });
    if (amount != null) {
      _debounce = Timer(const Duration(milliseconds: 400), () => setState(() => _amount = amount));
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      PaymentAmountField(label: 'Chuyển toàn bộ', remainingVnd: widget.remainingVnd, onChanged: _changeAmount),
      SizedBox(height: 8.h),
      if (_full || _amount != null)
        _QrImage(key: ValueKey(_amount), repo: widget.repo, requestId: widget.requestId, amount: _amount)
      else
        SizedBox(
          height: 240.r,
          child: const Center(child: AppText('Nhập số tiền để tạo mã QR', fontSize: 14, textColor: ColorName.gray55)),
        ),
    ],
  );
}

/// G4 [7]: mỗi số tiền có một bộ tải riêng để phản hồi cũ không thay mã mới.
class _QrImage extends StatefulWidget {
  const _QrImage({super.key, required this.repo, required this.requestId, required this.amount});
  final ChangeOrdersRepository repo;
  final String requestId;
  final int? amount;

  @override
  State<_QrImage> createState() => _QrImageState();
}

/// G4 [7]: tải lại đúng số tiền đã chọn khi thử lại.
class _QrImageState extends State<_QrImage> {
  late final _loader = AsyncLoader<Uint8List>(() => widget.repo.qrSvg(widget.requestId, amount: widget.amount));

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
