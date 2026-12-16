/// SĐT lưu dạng E.164 (+84912345678) → hiện kiểu Việt Nam: 0912 345 678.
String displayPhone(String? e164) {
  if (e164 == null || e164.isEmpty) return '';
  final local = e164.startsWith('+84') ? '0${e164.substring(3)}' : e164;
  if (local.length != 10) return local;
  return '${local.substring(0, 4)} ${local.substring(4, 7)} ${local.substring(7)}';
}
