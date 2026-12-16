import 'dart:async';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/foundation.dart';

import '../../core/network/api_exception.dart';
import '../../core/result/result.dart';
import '../task/background_tasks.dart';
import '../utils/notify.dart';

/// 1 file cần tải lên (bytes giữ trong RAM để hiện ảnh nhỏ ngay khi chọn, chạy được cả web).
@immutable
class UploadFile {
  const UploadFile(this.name, this.bytes);
  final String name;
  final Uint8List bytes;

  int get size => bytes.length;
}

enum UploadStatus { queued, uploading, done, failed, cancelled }

/// Trạng thái 1 file trong hàng đợi.
class UploadItem<T> {
  UploadItem(this.id, this.file);
  final int id;
  final UploadFile file;
  UploadStatus status = UploadStatus.queued;

  /// 0–1 phần đã gửi (Dio onSendProgress). Tới 1 mà chưa xong = server đang xử lý.
  double progress = 0;
  String? error;
  T? result;
  CancelToken? _cancel;

  bool get active => status == UploadStatus.queued || status == UploadStatus.uploading;
}

/// Hàm tải 1 file: gọi repository với onProgress + cancelToken.
typedef UploadOne<T> =
    Future<Result<T>> Function(UploadFile file, void Function(double) onProgress, CancelToken cancel);

/// Hàng đợi tải lên dùng chung (ảnh khu vực, logo, ảnh vật liệu…): theo dõi từng file (chờ, %, xong, lỗi, huỷ),
/// tải song song tối đa [concurrency] file, huỷ / thử lại từng file. Cả lượt chạy là 1 tác vụ nền nên thanh tiến
/// trình trên cùng hiện % tổng và có thông báo xong / lỗi (+ Thử lại các file lỗi).
class UploadController<T> extends ChangeNotifier {
  UploadController({required this.upload, required this.tasks, this.concurrency = 2});

  final UploadOne<T> upload;
  final BackgroundTasks tasks;
  final int concurrency;

  final List<UploadItem<T>> _items = [];
  int _nextId = 0;
  bool _disposed = false;

  List<UploadItem<T>> get items => List.unmodifiable(_items);
  bool get busy => _items.any((i) => i.active);
  int get doneCount => _items.where((i) => i.status == UploadStatus.done).length;
  int get failedCount => _items.where((i) => i.status == UploadStatus.failed).length;

  /// % tổng theo dung lượng các file chưa huỷ (file xong tính 100%).
  double get progress {
    final live = _items.where((i) => i.status != UploadStatus.cancelled);
    final total = live.fold<int>(0, (s, i) => s + i.file.size);
    if (total == 0) return 0;
    final sent = live.fold<double>(0, (s, i) => s + i.file.size * (i.status == UploadStatus.done ? 1 : i.progress));
    return sent / total;
  }

  /// Kết quả các file đã xong, theo thứ tự chọn.
  List<T> get results => [
    for (final i in _items)
      if (i.status == UploadStatus.done) i.result as T,
  ];

  void _changed() => notifyOutsideBuild(() {
    if (!_disposed) notifyListeners();
  });

  /// Thêm [files] vào hàng đợi rồi tải tất cả như 1 tác vụ nền tên [label].
  /// Ok(kết quả theo thứ tự) khi mọi file (không tính file huỷ) xong; Err nếu có file lỗi (thông báo có Thử lại).
  Future<Result<List<T>>> start(List<UploadFile> files, {required String label, String Function(List<T>)? success}) {
    for (final f in files) {
      _items.add(UploadItem<T>(_nextId++, f));
    }
    _changed();
    _success = success ?? (r) => 'Đã tải lên ${r.length} file';
    // Nút "Thử lại" của thông báo lỗi chạy lại đúng hàm này: xếp lại mọi file lỗi rồi tải.
    return tasks.run<List<T>>(label, (p) {
      _requeue((i) => i.status == UploadStatus.failed);
      return _drain(p);
    }, success: _success);
  }

  String Function(List<T>) _success = (r) => 'Đã tải lên ${r.length} file';

  void _requeue(bool Function(UploadItem<T>) which) {
    for (final i in _items.where(which)) {
      i
        ..status = UploadStatus.queued
        ..progress = 0
        ..error = null;
    }
    _changed();
  }

  /// Tải hết file đang chờ.
  Future<Result<List<T>>> _drain(ProgressCallback onProgress) async {
    void report() {
      _changed();
      onProgress(progress);
    }

    Future<void> worker() async {
      while (true) {
        final next = _items.where((i) => i.status == UploadStatus.queued).firstOrNull;
        if (next == null) return;
        await _one(next, report);
      }
    }

    await Future.wait([for (var k = 0; k < concurrency; k++) worker()]);
    final failed = _items.where((i) => i.status == UploadStatus.failed).toList();
    if (failed.isNotEmpty) {
      return Err(ApiException('UPLOAD_FAILED', '${failed.length}/${_items.length} file lỗi: ${failed.first.error}'));
    }
    return Ok(results);
  }

  Future<void> _one(UploadItem<T> it, void Function() report) async {
    it
      ..status = UploadStatus.uploading
      ..progress = 0
      .._cancel = CancelToken();
    report();
    final r = await upload(it.file, (f) {
      it.progress = f.clamp(0.0, 1.0);
      report();
    }, it._cancel!);
    if (it.status == UploadStatus.cancelled) {
      report();
      return;
    }
    switch (r) {
      case Ok(:final value):
        it
          ..status = UploadStatus.done
          ..progress = 1
          ..result = value;
      case Err(:final error) when error.code == ApiException.cancelled:
        it.status = UploadStatus.cancelled;
      case Err(:final error):
        it
          ..status = UploadStatus.failed
          ..error = error.message;
    }
    report();
  }

  /// Huỷ 1 file đang chờ / đang tải.
  void cancel(int id) {
    final it = _items.where((i) => i.id == id).firstOrNull;
    if (it == null || !it.active) return;
    it.status = UploadStatus.cancelled;
    it._cancel?.cancel('Người dùng huỷ');
    _changed();
  }

  void cancelAll() {
    for (final i in _items.where((i) => i.active).toList()) {
      cancel(i.id);
    }
  }

  /// Thử lại 1 file lỗi (tác vụ nền riêng). Lỗi tiếp thì "Thử lại" ở thông báo xếp lại mọi file lỗi.
  Future<Result<List<T>>> retry(int id, {required String label}) {
    var first = true;
    return tasks.run<List<T>>(label, (p) {
      _requeue((i) => i.status == UploadStatus.failed && (!first || i.id == id));
      first = false;
      return _drain(p);
    }, success: _success);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
