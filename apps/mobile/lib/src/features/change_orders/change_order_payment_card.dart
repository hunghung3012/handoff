import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:intl/intl.dart';

import '../../common/common.dart';
import '../../common/utils/download/save_file.dart';
import '../../core/di/injector.dart';
import '../../core/network/api_exception.dart';
import '../../core/photos/project_photos_repository.dart';
import '../../core/result/result.dart';
import '../estimates/data/estimates_repository.dart' show Json;
import 'change_order_qr.dart';
import 'change_orders_repository.dart';

/// G4 [6]: giờ chuyển khoản và giờ thanh toán luôn theo giờ Việt Nam, kể cả khi mở ở nước ngoài.
String _vietnamTime(String iso) {
  final time = DateTime.parse(iso).toUtc().add(const Duration(hours: 7));
  return DateFormat('HH:mm dd/MM/yyyy').format(time);
}

/// G4 [7]: thẻ phát sinh dùng chung, chỉ thợ được ghi nhận tiền mặt khi chưa đủ.
class ChangeOrderPaymentCard extends StatelessWidget {
  const ChangeOrderPaymentCard({
    super.key,
    required this.title,
    required this.details,
    required this.payment,
    required this.repo,
    this.onRecordCash,
  });

  final String title;
  final Widget details;
  final Json payment;
  final ChangeOrdersRepository repo;
  final VoidCallback? onRecordCash;

  @override
  Widget build(BuildContext context) {
    final (label, accent, background, border) = switch (payment['status']) {
      'paid' => ('Đã thanh toán', Colors.green.shade900, Colors.green.shade100, Colors.green.shade300),
      'partial' => ('Trả một phần', Colors.orange.shade900, Colors.orange.shade100, Colors.orange.shade300),
      _ => ('Chờ thanh toán', ColorName.primary, Colors.white, ColorName.grayE8),
    };
    final transactions = (payment['transactions'] as List).cast<Json>();
    return Container(
      padding: EdgeInsets.all(20.r),
      decoration: BoxDecoration(
        color: background,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(24.r),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                flex: 3,
                child: AppText(title, fontSize: 18, fontWeight: FontWeight.w800, textAlign: TextAlign.left),
              ),
              SizedBox(width: 8.w),
              Flexible(
                flex: 2,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: StatusPill(label: label, color: accent),
                ),
              ),
            ],
          ),
          SizedBox(height: 14.h),
          details,
          Divider(height: 32.h, color: border),
          if (payment['status'] == 'paid')
            _paid()
          else ...[
            if (onRecordCash != null && (payment['status'] == 'pending' || payment['status'] == 'partial')) ...[
              AppButton(
                key: Key('co-cash-${payment['requestId']}'),
                title: 'Đã nhận tiền mặt',
                buttonType: ButtonType.outline,
                prefixIcon: const Icon(Icons.payments_outlined, color: ColorName.primary),
                spacing: 8,
                onPressed: onRecordCash!,
              ),
              SizedBox(height: 16.h),
            ],
            _TransferInstructions(payment: payment, repo: repo, accent: accent),
          ],
          if (transactions.isNotEmpty) ...[
            SizedBox(height: 20.h),
            const AppText('Lịch sử thanh toán', textAlign: TextAlign.left, fontSize: 16, fontWeight: FontWeight.w700),
            for (final tx in transactions) ...[SizedBox(height: 8.h), _TransactionRow(transaction: tx)],
          ],
        ],
      ),
    );
  }

  /// G4 [6]: đã nhận đủ thì thay toàn bộ hướng dẫn chuyển khoản bằng biên nhận.
  Widget _paid() {
    final over = payment['overVnd'] as int;
    final paidAt = payment['paidAt'] as String?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.check_circle_rounded, color: Colors.green.shade800),
            SizedBox(width: 8.w),
            Expanded(
              child: AppText(
                paidAt == null ? 'Đã nhận đủ tiền' : 'Đã thanh toán lúc ${_vietnamTime(paidAt)}',
                textAlign: TextAlign.left,
                textColor: Colors.green.shade900,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        if (over > 0) ...[
          SizedBox(height: 8.h),
          AppText('Thừa ${vnd(over)}', fontWeight: FontWeight.w700, textColor: Colors.green.shade900),
        ],
        SizedBox(height: 14.h),
        AppButton(
          key: Key('co-receipt-${payment['requestId']}'),
          title: 'Tải biên nhận PDF',
          prefixIcon: const Icon(Icons.download_rounded, color: ColorName.white),
          spacing: 8,
          onPressed: _downloadReceipt,
        ),
      ],
    );
  }

  /// G4 [6]: tải qua repository, báo tiến độ và lỗi lưu tệp như các PDF khác của dự án.
  Future<void> _downloadReceipt() async {
    final filename = 'bien-nhan-${payment['code']}.pdf';
    await getIt<BackgroundTasks>().run<String>('Tải $filename', (onProgress) async {
      final result = await repo.receipt(payment['requestId'] as String, onProgress: onProgress);
      return switch (result) {
        Ok(:final value) => switch (await saveBytes(value, filename, 'application/pdf')) {
          null => Ok(filename),
          final error => Err(ApiException('SAVE_FAILED', error)),
        },
        Err(:final error) => Err(error),
      };
    }, success: (file) => 'Đã tải $file');
  }
}

/// G4 [7]: khởi tạo lại lựa chọn QR khi số còn thiếu thay đổi.
class _TransferInstructions extends StatelessWidget {
  const _TransferInstructions({required this.payment, required this.repo, required this.accent});

  final Json payment;
  final ChangeOrdersRepository repo;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final amount = payment['amountVnd'] as int;
    final received = payment['receivedVnd'] as int;
    final bank = payment['bank'] as Json;
    final requestId = payment['requestId'] as String;
    final remaining = payment['remainingVnd'] as int;
    final qr = Container(
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16.r)),
      padding: EdgeInsets.all(10.r),
      child: ChangeOrderQr(
        key: ValueKey((requestId, remaining)),
        repo: repo,
        requestId: requestId,
        remainingVnd: remaining,
      ),
    );
    final info = Column(
      children: [
        _field('Ngân hàng', bank['bankName'] as String? ?? 'BIN ${bank['bin']}'),
        _field('Số tài khoản', bank['accountNo'] as String, copy: 'Chép số tài khoản'),
        _field('Chủ tài khoản', bank['accountName'] as String),
        _field('Nội dung chuyển khoản', payment['code'] as String, copy: 'Chép mã chuyển khoản', code: true),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppText('Đã nhận ${vnd(received)} / ${vnd(amount)}', textAlign: TextAlign.left, fontWeight: FontWeight.w600),
        SizedBox(height: 8.h),
        LinearProgressIndicator(
          value: amount > 0 ? (received / amount).clamp(0.0, 1.0) : 0,
          color: accent,
          minHeight: 7.h,
          backgroundColor: Colors.black.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8.r),
        ),
        if (payment['status'] == 'partial') ...[
          SizedBox(height: 12.h),
          AppText(
            'Còn thiếu ${vnd(remaining)}',
            textAlign: TextAlign.left,
            fontWeight: FontWeight.w700,
            textColor: accent,
            fontSize: 17,
          ),
          SizedBox(height: 6.h),
          const AppText('QR đã đổi sang phần còn thiếu', fontSize: 14, textAlign: TextAlign.left),
        ],
        SizedBox(height: 16.h),
        LayoutBuilder(
          builder: (_, constraints) => constraints.maxWidth >= 560
              ? Row(
                  children: [
                    SizedBox(width: 240, child: qr),
                    SizedBox(width: 24.w),
                    Expanded(child: info),
                  ],
                )
              : Column(
                  children: [
                    Center(child: SizedBox(width: 260, child: qr)),
                    SizedBox(height: 8.h),
                    info,
                  ],
                ),
        ),
      ],
    );
  }

  /// G4 [6]: sao chép nguyên chuỗi từ gateway, giữ cả số 0 đầu tài khoản.
  Widget _field(String label, String value, {String? copy, bool code = false}) => Padding(
    padding: EdgeInsets.symmetric(vertical: 7.h),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppText(label, textAlign: TextAlign.left, fontSize: 13, textColor: ColorName.gray55),
              SizedBox(height: 5.h),
              AppText(
                value,
                textAlign: TextAlign.left,
                fontSize: code ? 18 : 16,
                fontWeight: FontWeight.w700,
                textColor: code ? ColorName.primary : ColorName.black07,
              ),
            ],
          ),
        ),
        if (copy != null)
          Builder(
            builder: (context) => IconButton(
              key: Key('co-copy-${code ? 'code' : 'account'}-${payment['requestId']}'),
              tooltip: copy,
              icon: const Icon(Icons.copy_rounded, color: ColorName.primary),
              onPressed: () async {
                try {
                  await Clipboard.setData(ClipboardData(text: value));
                  if (context.mounted) context.toast('Đã chép ${label.toLowerCase()}');
                } on PlatformException {
                  if (context.mounted) context.toast('Không thể sao chép. Vui lòng nhập thủ công.');
                }
              },
            ),
          ),
      ],
    ),
  );
}

/// G4 [7]: phân biệt tiền mặt có bằng chứng với chuyển khoản có mã giao dịch.
class _TransactionRow extends StatelessWidget {
  const _TransactionRow({required this.transaction});
  final Json transaction;

  @override
  Widget build(BuildContext context) {
    final tx = transaction;
    final cash = tx['method'] == 'cash';
    final color = cash ? Colors.blue : Colors.green;
    final details = [
      _vietnamTime(tx['transactionAt'] as String),
      if (!cash) ...[tx['gateway'], tx['referenceCode'] ?? tx['providerTxId'], tx['content']],
    ].join('  ·  ');
    return Container(
      key: Key('co-transaction-${tx['providerTxId']}'),
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 12.h),
      decoration: BoxDecoration(
        color: color.shade50,
        border: Border.all(color: color.shade200),
        borderRadius: BorderRadius.circular(12.r),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: AppText(
                  cash ? 'Tiền mặt' : 'Chuyển khoản',
                  textAlign: TextAlign.left,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  textColor: color.shade900,
                ),
              ),
              SizedBox(width: 8.w),
              Flexible(
                child: AppText(
                  vnd(tx['amountVnd'] as int),
                  textColor: color.shade900,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  maxLines: 1,
                  enableAutoResize: true,
                ),
              ),
            ],
          ),
          SizedBox(height: 6.h),
          Tooltip(
            message: details,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: AppText(details, fontSize: 13, maxLines: 1),
            ),
          ),
          if (cash) ...[
            if (tx['note'] case final String note) ...[
              SizedBox(height: 6.h),
              AppText(note, textAlign: TextAlign.left, fontSize: 14),
            ],
            PhotoThumbs(photos: AttachedPhoto.listFrom(tx['photos'])),
          ],
        ],
      ),
    );
  }
}
