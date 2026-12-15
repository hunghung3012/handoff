import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/network/api_exception.dart';
import '../../core/result/result.dart';
import '../utils/notify.dart';

/// Báo tiến độ 0–1 (vd. từ Dio onSendProgress). Không gọi → thanh chạy liên tục.
typedef ProgressCallback = void Function(double fraction);

/// Một tác vụ nền đang chạy (tải ảnh, đo, tạo PDF…).
@immutable
class TaskInfo {
  const TaskInfo(this.id, this.label, [this.progress]);
  final int id;
  final String label;

  /// 0–1, null = chưa biết (chạy liên tục).
  final double? progress;
}

/// Kết quả của 1 tác vụ để báo người dùng (TaskFeedback hiện SnackBar).
@immutable
class TaskOutcome {
  const TaskOutcome({required this.label, required this.message, required this.ok, this.retry});
  final String label;
  final String message;
  final bool ok;

  /// Có → SnackBar lỗi hiện nút "Thử lại" (chạy lại đúng tác vụ đó).
  final VoidCallback? retry;
}

/// Theo dõi tác vụ nền dùng chung toàn app (đăng ký 1 lần ở GetIt).
/// - GlobalTopProgressBar nghe [isBusy]/[progress] → thanh mảnh trên cùng.
/// - TaskFeedback nghe [outcomes] → SnackBar xong / lỗi + Thử lại.
/// Không chặn thao tác: người dùng vẫn bấm, chuyển màn khi tác vụ chạy (tác vụ không gắn với widget).
class BackgroundTasks extends ChangeNotifier {
  final _running = <int, TaskInfo>{};
  final _outcomes = StreamController<TaskOutcome>.broadcast();
  int _nextId = 0;

  List<TaskInfo> get running => List.unmodifiable(_running.values);
  bool get isBusy => _running.isNotEmpty;

  /// Tiến độ chung khi MỌI tác vụ đang chạy đều báo %, ngược lại null (chạy liên tục).
  double? get progress {
    if (_running.isEmpty || _running.values.any((t) => t.progress == null)) return null;
    return _running.values.map((t) => t.progress!).reduce((a, b) => a + b) / _running.length;
  }

  Stream<TaskOutcome> get outcomes => _outcomes.stream;

  /// Chạy [work] như 1 tác vụ nền tên [label]. Trả lại đúng Result để màn hình xử lý tiếp.
  /// [success] → câu báo khi xong (mặc định "<label>: xong"); [silent] → không báo (chỉ hiện thanh);
  /// [retryable] → lỗi có nút "Thử lại".
  Future<Result<T>> run<T>(
    String label,
    Future<Result<T>> Function(ProgressCallback onProgress) work, {
    String Function(T value)? success,
    bool retryable = true,
    bool silent = false,
  }) async {
    final id = _nextId++;
    _running[id] = TaskInfo(id, label);
    _notify();
    late Result<T> r;
    try {
      r = await work((f) {
        if (!_running.containsKey(id)) return;
        _running[id] = TaskInfo(id, label, f.clamp(0.0, 1.0));
        _notify();
      });
    } on Object catch (e) {
      r = Err(ApiException('TASK_FAILED', '$e'));
    } finally {
      _running.remove(id);
      _notify();
    }
    if (!silent && !_outcomes.isClosed) {
      _outcomes.add(
        r.when(
          ok: (v) => TaskOutcome(label: label, ok: true, message: success?.call(v) ?? '$label: xong'),
          err: (e) => TaskOutcome(
            label: label,
            ok: false,
            message: '$label lỗi: ${e.message}',
            retry: retryable ? () => run(label, work, success: success, retryable: retryable) : null,
          ),
        ),
      );
    }
    return r;
  }

  bool _disposed = false;

  /// Báo thanh tiến trình; hoãn tới cuối frame nếu đang build (common/utils/notify.dart).
  void _notify() => notifyOutsideBuild(() {
        if (!_disposed) notifyListeners();
      });

  @override
  void dispose() {
    _disposed = true;
    _outcomes.close();
    super.dispose();
  }
}
