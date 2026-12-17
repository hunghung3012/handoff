import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../common/upload/photo_attach.dart' show PickPhotos, pickWithImagePicker;
import '../../../core/network/api_exception.dart';
import '../../../core/result/result.dart';
import '../data/room_conditions_repository.dart';
import '../domain/room_condition.dart';

/// Tải 1 ảnh khảo sát lên dự án, trả id ảnh (ProjectPhotosRepository.upload kind survey).
typedef UploadSurveyPhoto = Future<Result<String>> Function(List<int> bytes, String filename);

/// State của 1 khu vực: tải, hỏi lại khi đang phân tích (lỗi hiện dần), các thao tác của thợ.
/// Dùng chung cho trang tình trạng và màn xem ảnh theo lỗi (cùng dữ liệu, cùng lượt hỏi lại).
class RoomConditionController extends ChangeNotifier {
  RoomConditionController({
    required this.repo,
    required this.projectId,
    required this.roomId,
    required this.uploadPhoto,
    this.pick = pickWithImagePicker,
    this.pollEvery = const Duration(milliseconds: 1500),
    RoomCondition? initial,
  }) : _data = initial;

  final RoomConditionsRepository repo;
  final String projectId;
  final String roomId;
  final UploadSurveyPhoto uploadPhoto;
  final PickPhotos pick;
  final Duration pollEvery;

  static const maxPerPick = 10;

  RoomCondition? _data;
  ApiException? error;
  bool loading = false;

  /// Đang tải ảnh lên: (đã xong, tổng).
  (int, int)? uploading;

  /// Loại lỗi đang gửi tick (khoá ô tick tới khi xong).
  final Set<String> busyLabels = {};
  bool confirming = false;
  Timer? _timer;
  bool _disposed = false;

  RoomCondition? get data => _data;
  bool get running => uploading != null || (_data?.progress.running ?? false);

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _apply(Result<RoomCondition> r) {
    switch (r) {
      case Ok(:final value):
        _data = value;
        error = null;
      case Err(:final error):
        this.error = error;
    }
    _schedule();
    _notify();
  }

  /// Còn ảnh đang phân tích → hỏi lại sau [pollEvery]; xong thì dừng.
  void _schedule() {
    _timer?.cancel();
    if (_disposed || !(_data?.progress.running ?? false)) return;
    _timer = Timer(pollEvery, refresh);
  }

  Future<void> refresh() async {
    loading = true;
    _notify();
    final r = await repo.get(projectId, roomId);
    loading = false;
    if (_disposed) return;
    _apply(r);
  }

  /// Chọn ảnh → tải từng ảnh lên (ảnh khảo sát) → gửi đánh giá. Trả thông báo lỗi (null = ổn).
  Future<String?> addPhotos() async {
    final files = await pick(maxPerPick);
    if (files.isEmpty || _disposed) return null;
    uploading = (0, files.length);
    _notify();
    final ids = <String>[];
    String? firstError;
    for (final f in files) {
      final r = await uploadPhoto(f.bytes, f.name);
      if (_disposed) return null;
      switch (r) {
        case Ok(:final value):
          ids.add(value);
        case Err(:final error):
          firstError ??= error.message;
      }
      uploading = (uploading!.$1 + 1, files.length);
      _notify();
    }
    uploading = null;
    if (ids.isEmpty) {
      _notify();
      return firstError ?? 'Không tải được ảnh';
    }
    final r = await repo.addPhotos(projectId, roomId, ids);
    if (_disposed) return null;
    _apply(r);
    return switch (r) {
      Err(:final error) => error.message,
      Ok() => firstError,
    };
  }

  Future<String?> toggle(String label, bool checked) async {
    busyLabels.add(label);
    _notify();
    final r = await repo.setFinding(projectId, roomId, label, checked: checked);
    busyLabels.remove(label);
    if (_disposed) return null;
    _apply(r);
    return r is Err<RoomCondition> ? r.error.message : null;
  }

  Future<String?> confirm() async {
    confirming = true;
    _notify();
    final r = await repo.confirm(projectId, roomId);
    confirming = false;
    if (_disposed) return null;
    _apply(r);
    return r is Err<RoomCondition> ? r.error.message : null;
  }

  Future<String?> retry(String photoId) async {
    final r = await repo.retry(photoId);
    if (_disposed) return null;
    _apply(r);
    return r is Err<RoomCondition> ? r.error.message : null;
  }

  Future<String?> remove(String photoId) async {
    final r = await repo.remove(photoId);
    if (_disposed) return null;
    _apply(r);
    return r is Err<RoomCondition> ? r.error.message : null;
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
