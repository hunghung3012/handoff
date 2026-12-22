import 'package:intl/intl.dart';

import '../../common/common.dart';
import '../../common/utils/download/save_file.dart';
import '../../core/di/injector.dart';
import '../../core/network/api_exception.dart';
import '../../core/result/result.dart';
import 'change_orders_repository.dart';

/// G4 [8]: thẻ phát sinh và tin chat cùng hiển thị giờ giao dịch theo giờ Việt Nam.
String paymentTime(String iso) {
  final time = DateTime.parse(iso).toUtc().add(const Duration(hours: 7));
  return DateFormat('HH:mm dd/MM/yyyy').format(time);
}

/// G4 [8]: tải biên nhận từ thẻ hoặc chat, báo tiến độ và lỗi lưu tệp qua TaskFeedback.
Future<void> downloadPaymentReceipt(ChangeOrdersRepository repo, String requestId, String code) async {
  final filename = 'bien-nhan-$code.pdf';
  await getIt<BackgroundTasks>().run<String>('Tải $filename', (onProgress) async {
    final result = await repo.receipt(requestId, onProgress: onProgress);
    return switch (result) {
      Ok(:final value) => switch (await saveBytes(value, filename, 'application/pdf')) {
        null => Ok(filename),
        final error => Err(ApiException('SAVE_FAILED', error)),
      },
      Err(:final error) => Err(error),
    };
  }, success: (file) => 'Đã tải $file');
}
