import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../change_orders/cash_location_link.dart';
import '../../change_orders/change_orders_repository.dart';
import '../../change_orders/payment_receipt.dart';
import '../domain/direct_chat.dart';

/// G4 [8]: tin thanh toán dùng cả chiều rộng cuộc chat, không có thao tác của bong bóng tin thường.
class ChatPaymentCard extends StatelessWidget {
  const ChatPaymentCard({super.key, required this.payment, required this.expanded, required this.onToggle});

  final ChatPayment payment;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final green = Colors.green.shade900;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: Colors.green.shade50,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: Colors.green.shade300),
        ),
        clipBehavior: Clip.antiAlias,
        child: Semantics(
          expanded: expanded,
          child: InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.payments_outlined, color: green),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Đã nhận ${vnd(payment.amountVnd)} · ${payment.label}',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: green),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${payment.projectName} · ${paymentTime(payment.transactionAt)}',
                              style: TextStyle(fontSize: 13, color: green),
                            ),
                          ],
                        ),
                      ),
                      Icon(expanded ? Icons.expand_less : Icons.expand_more, color: green),
                    ],
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOut,
                    alignment: Alignment.topCenter,
                    child: expanded ? _details(context) : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// G4 [8], [3]: hiện địa điểm khi xổ tin tiền mặt, chỉ cho tải biên nhận khi đã đủ.
  Widget _details(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Divider(color: Colors.green.shade200, height: 24),
      if (payment.title case final title?) Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      Text(payment.cash ? 'Tiền mặt' : 'Chuyển khoản'),
      if (payment.cash) ...[
        if (payment.note case final note?) Text(note),
        if (payment.location case final place?) CashLocationLink(place: place),
      ] else ...[
        if (payment.gateway case final bank?) Text('Ngân hàng $bank'),
        if (payment.referenceCode case final reference?) Text('Mã giao dịch $reference'),
      ],
      const SizedBox(height: 8),
      Text('Đã nhận ${vnd(payment.receivedVnd)} / ${vnd(payment.totalVnd)}'),
      Text(
        payment.paid ? 'Đã thanh toán đủ' : 'Còn thiếu ${vnd(payment.remainingVnd)}',
        style: TextStyle(fontWeight: FontWeight.w700, color: Colors.green.shade900),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          OutlinedButton(onPressed: () => context.go(payment.projectLocation), child: const Text('Xem phát sinh')),
          if (payment.paid)
            TextButton.icon(
              onPressed: () => downloadPaymentReceipt(getIt<ChangeOrdersRepository>(), payment.requestId, payment.code),
              icon: const Icon(Icons.download_rounded),
              label: const Text('Tải biên nhận'),
            ),
        ],
      ),
    ],
  );
}
