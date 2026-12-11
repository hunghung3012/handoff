import 'package:intl/intl.dart';

/// Chỉ HIỂN THỊ tiền (số nguyên đồng từ gateway). Không cộng/nhân tiền ở app (AGENTS.md luật 1).
final _vnd = NumberFormat.decimalPattern('vi_VN');

String vnd(num? v) => v == null ? '–' : '${_vnd.format(v)} đ';

/// Khoảng giá min – max, nhấn mạnh median.
String vndRange(Map<String, dynamic>? m) =>
    m == null ? '–' : '${vnd(m['median'] as num?)}  (${vnd(m['min'] as num?)} – ${vnd(m['max'] as num?)})';
