import 'package:intl/intl.dart';

/// App cũ: DateFormat.yMMMd (Oct 30, 2026). Tiếng Việt: 30/10/2026.
extension DateTimeX on DateTime? {
  String get localized {
    if (this == null) return '';
    return DateFormat('dd/MM/yyyy').format(this!.toLocal());
  }
}
