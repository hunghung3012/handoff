import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// Gọi [notify] (vd. notifyListeners) an toàn: nếu đang trong pha build (vd. màn gọi load() ở initState khi route
/// đang dựng) thì hoãn tới cuối frame — báo widget khác dựng lại giữa lúc build là lỗi
/// "setState() or markNeedsBuild() called during build". Ngoài pha build (hoặc chưa có binding, vd. unit test) gọi ngay.
void notifyOutsideBuild(VoidCallback notify) {
  SchedulerBinding? binding;
  try {
    binding = SchedulerBinding.instance;
  } on FlutterError {
    binding = null;
  }
  if (binding != null && binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
    binding.addPostFrameCallback((_) => notify());
  } else {
    notify();
  }
}
