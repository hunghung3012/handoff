import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:intl/intl.dart';

import '../../common/common.dart';

/// G4 [7]: dùng chung cách nhóm hàng nghìn và giữ con trỏ khi lập và thanh toán phát sinh.
class DongFormatter extends TextInputFormatter {
  static final _dong = NumberFormat.decimalPattern('vi_VN');
  static String format(int amount) => _dong.format(amount);

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll('.', '');
    if (digits.isEmpty) return TextEditingValue.empty;
    if (!RegExp(r'^[0-9]+$').hasMatch(digits)) return oldValue;
    if (digits.length > 11) return newValue;
    final text = format(int.parse(digits));
    final cursor = newValue.selection.isValid ? newValue.selection.extentOffset : newValue.text.length;
    var right = newValue.text.substring(cursor).replaceAll('.', '').length;
    var offset = text.length;
    while (offset > 0 && right > 0) {
      if (text[--offset] != '.') right--;
    }
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}

/// G4 [7]: chọn toàn bộ hoặc nhập một phần trong giới hạn gateway trả về.
class PaymentAmountField extends StatefulWidget {
  const PaymentAmountField({super.key, required this.label, required this.remainingVnd, required this.onChanged});

  final String label;
  final int remainingVnd;
  final void Function(bool full, int? amountVnd) onChanged;

  @override
  State<PaymentAmountField> createState() => _PaymentAmountFieldState();
}

/// G4 [7]: báo null khi số tiền nhập chưa hợp lệ để ẩn QR và chặn ghi tiền mặt.
class _PaymentAmountFieldState extends State<PaymentAmountField> {
  bool _full = true;
  String? _error;

  void _edit(String text) {
    final amount = int.tryParse(text.replaceAll('.', ''));
    final valid = amount != null && amount >= 1 && amount <= widget.remainingVnd;
    setState(() => _error = valid ? null : 'Nhập từ 1 đ đến ${vnd(widget.remainingVnd)}');
    widget.onChanged(false, valid ? amount : null);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: AppText('${widget.label} (${vnd(widget.remainingVnd)})', fontSize: 14, textAlign: TextAlign.left),
        value: _full,
        onChanged: (value) {
          setState(() {
            _full = value!;
            _error = null;
          });
          widget.onChanged(_full, null);
        },
      ),
      if (!_full)
        AppTextField(
          hintText: 'Số tiền',
          keyboardType: TextInputType.number,
          inputFormatters: [DongFormatter()],
          textSuffix: const AppText('đ'),
          borderRadius: BorderRadius.circular(12.r),
          errorText: _error,
          onChanged: _edit,
        ),
    ],
  );
}
