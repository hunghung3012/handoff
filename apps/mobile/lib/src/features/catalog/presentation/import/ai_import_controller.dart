import 'dart:async';

import 'package:dio/dio.dart' show FormData, MultipartFile;
import 'package:flutter/foundation.dart';

import '../../../../common/common.dart';
import '../../../../core/result/result.dart';
import '../../../assistant/presentation/assistant_turn_controller.dart';
import '../../../direct_chat/data/chat_socket.dart';
import '../../data/catalog_repository.dart';
import '../../domain/material.dart';
import '../../domain/material_import.dart';

/// C6 [5]: giữ bytes cục bộ đến khi đọc xong để có thể thử lại cả lỗi mạng và lỗi đọc.
class ImportUpload {
  ImportUpload(this.file);
  final UploadFile file;
  double progress = 0;
  String? error;
}

/// C6 [5]: một phiên, một kênh realtime. POST tin nhắn trả kết quả trực tiếp,
/// còn thay đổi file chạy lượt nền nên đọc lại phiên khi assistant.done.
class AiImportController extends ChangeNotifier {
  AiImportController(this.repo, this.session, ChatRealtime realtime)
      : turn = AssistantTurnController(realtime, idKey: 'importId') {
    turn.attach();
    _events = realtime.events.listen(_onEvent);
    if (session.hasSource) unawaited(_loadFiles());
  }

  final CatalogRepository repo;
  ImportSession session;
  final AssistantTurnController turn;
  late final StreamSubscription<Json> _events;
  final files = ValueNotifier<List<ImportFile>>([]);
  final uploads = <ImportUpload>[];
  final _originals = <String, UploadFile>{};
  final _removed = <String>{};
  Timer? _poll;
  int _revision = 0;
  bool _disposed = false;
  bool _background = false;
  bool mutating = false;
  bool loadingFiles = false;
  String? error;
  ImportMessage? pending;

  bool get busy => mutating || _background || pending != null;

  /// C6 [8]: WS `import.file` thường về trước khi POST trả danh sách: bản đã gửi xong mà server đã có file
  /// cùng tên thì không hiện nữa (tránh 1 file hiện 2 dòng "Đang tải 100%" + "Đang đọc").
  List<ImportUpload> get visibleUploads {
    final names = <String, int>{};
    for (final f in files.value) {
      names[f.name] = (names[f.name] ?? 0) + 1;
    }
    final shown = <ImportUpload>[];
    for (final u in uploads) {
      final left = names[u.file.name] ?? 0;
      if (u.error == null && u.progress >= 1 && left > 0) {
        names[u.file.name] = left - 1;
      } else {
        shown.add(u);
      }
    }
    return shown;
  }
  bool get reading => files.value.any((f) => f.reading);
  bool get canChangeFiles => !mutating && pending == null && !session.committed;
  bool canRetry(ImportFile f) => _originals.containsKey(f.id);
  String get id => session.id;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _loadFiles() async {
    loadingFiles = true;
    final rev = _revision;
    final r = await repo.importFiles(id);
    if (_disposed) return;
    loadingFiles = false;
    if (rev == _revision) {
      switch (r) {
        case Ok(:final value):
          files.value = value;
          if (reading) _startBackground();
        case Err(:final error):
          this.error = error.message;
      }
    }
    _changed();
  }

  /// C6 [5]: WS có thể báo ready trước khi POST trả uploaded, không lùi trạng thái.
  void _merge(ImportFile file, {bool remove = false}) {
    if (_removed.contains(file.id)) return;
    final list = [...files.value];
    final old = list.where((item) => item.id == file.id).firstOrNull;
    if (remove) {
      _removed.add(file.id);
      _originals.remove(file.id);
      list.remove(old);
    } else {
      if (old != null && old.status.index >= file.status.index) return;
      list.remove(old);
      list.add(file);
      list.sort((a, b) => a.position.compareTo(b.position));
      if (file.status == ImportFileStatus.ready) _originals.remove(file.id);
    }
    _revision++;
    files.value = list;
    if (old == null || remove || !_background) _startBackground();
    if (!reading && list.every((f) => f.status == ImportFileStatus.failed)) {
      unawaited(_refresh());
    }
    _changed();
  }

  void _startBackground() {
    _background = true;
    error = null;
    turn.begin(id);
    _schedulePoll();
  }

  void _onEvent(Json event) {
    if (event['importId'] != id || _disposed) return;
    if (event['type'] == 'import.file' && event['file'] is Json) {
      _merge(ImportFile.fromJson(event['file'] as Json), remove: event['removed'] == true);
    } else if (event['type'] == 'assistant.done' && _background) {
      unawaited(_refresh());
    }
  }

  /// C6 [5]: bù sự kiện thất lạc, dừng hỏi ngay khi có tin cuối, lỗi hoặc hết nguồn.
  void _schedulePoll() {
    _poll?.cancel();
    _poll = Timer(const Duration(seconds: 5), () => _refresh(poll: true));
  }

  Future<void> _refresh({bool poll = false}) async {
    _poll?.cancel();
    final rev = ++_revision;
    if (poll || reading) {
      final list = await repo.importFiles(id);
      if (_disposed || rev != _revision) return;
      switch (list) {
        case Ok(:final value):
          files.value = value;
          for (final f in value.where((f) => f.status == ImportFileStatus.ready)) {
            _originals.remove(f.id);
          }
          error = null;
        case Err(:final error):
          this.error = error.message;
          _schedulePoll();
          _changed();
          return;
      }
    }
    if (!reading) {
      final result = await repo.importSession(id);
      if (_disposed || rev != _revision) return;
      switch (result) {
        case Ok(:final value):
          error = null;
          if (value.messages.length > session.messages.length || value.errors.isNotEmpty ||
              files.value.every((f) => f.status == ImportFileStatus.failed)) {
            session = value;
            _background = false;
            turn.end();
          }
        case Err(:final error):
          this.error = error.message;
      }
    }
    if (_background) _schedulePoll();
    _changed();
  }

  /// C6 [5]: Dio gửi các phần theo thứ tự. Đo từng phần bằng FormData.length
  /// để cả tên UTF-8 và header multipart đều được tính trong % của đúng file.
  Future<void> upload(List<UploadFile> batch) async {
    if (!canChangeFiles || batch.isEmpty || _disposed) return;
    mutating = true;
    error = null;
    final current = batch.map(ImportUpload.new).toList();
    uploads.addAll(current);
    _changed();
    final form = FormData();
    final footer = form.length;
    final sizes = <int>[];
    for (final file in batch) {
      form.files.add(MapEntry('file', MultipartFile.fromBytes(file.bytes, filename: file.name)));
      sizes.add(form.length - footer);
      form.files.clear();
    }
    final total = sizes.fold(footer, (n, size) => n + size);
    final result = await repo.uploadImportFiles(id, [for (final f in batch) (f.bytes, f.name)], onProgress: (fraction) {
      var sent = (fraction * total).round();
      for (final (i, item) in current.indexed) {
        item.progress = (sent / sizes[i]).clamp(0, 1);
        sent -= sizes[i];
      }
      _changed();
    });
    if (_disposed) return;
    switch (result) {
      case Ok(:final value):
        uploads.removeWhere(current.contains);
        for (final (i, file) in value.indexed) {
          _merge(file);
          if (i < batch.length && files.value.any((f) => f.id == file.id && f.status != ImportFileStatus.ready)) {
            _originals[file.id] = batch[i];
          }
        }
      case Err(:final error):
        for (final u in current) {
          u.error = error.message;
        }
    }
    mutating = false;
    _changed();
  }

  void discard(ImportUpload item) {
    uploads.remove(item);
    _changed();
  }

  /// C6 [5]: endpoint chưa có retry riêng, xoá bản lỗi rồi gửi lại bytes đã chọn.
  Future<void> remove(ImportFile file, {bool retry = false}) async {
    if (!canChangeFiles) return;
    final original = _originals[file.id];
    mutating = true;
    error = null;
    _changed();
    final result = await repo.deleteImportFile(id, file.id);
    if (_disposed) return;
    mutating = false;
    switch (result) {
      case Ok():
        _merge(file, remove: true);
        if (retry && original != null) await upload([original]);
      case Err(:final error):
        this.error = error.message;
    }
    _changed();
  }

  /// C6 [5]: chat tự do hoặc gửi chung các đáp án cho tin mới nhất.
  Future<bool> send(String text) async {
    if (busy || session.committed || text.isEmpty) return false;
    error = null;
    pending = ImportMessage(fromUser: true, text: text, at: DateTime.now());
    turn.begin(id);
    _changed();
    final r = await repo.sendImportMessage(id, text);
    if (_disposed) return false;
    pending = null;
    turn.end();
    switch (r) {
      case Ok(:final value):
        session = value;
      case Err(:final error):
        this.error = error.message;
    }
    _changed();
    return r is Ok;
  }

  @override
  void dispose() {
    _disposed = true;
    _poll?.cancel();
    unawaited(_events.cancel());
    turn.dispose();
    files.dispose();
    super.dispose();
  }
}
