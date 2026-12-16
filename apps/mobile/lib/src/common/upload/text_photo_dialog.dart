import 'package:flutter/material.dart';

import '../../core/di/injector.dart';
import '../../core/photos/project_photos_repository.dart';
import '../task/background_tasks.dart';
import 'photo_attach.dart';

/// Hộp nhập vài ô chữ + ảnh đính kèm (ghi lỗi, báo đã sửa, báo đã chuyển tiền…). Ảnh tải ngay lên dự án
/// với [kind]; nút OK chờ ảnh tải xong. Trả (các ô chữ đã trim, id ảnh) hoặc null nếu huỷ.
class TextPhotoDialog extends StatefulWidget {
  const TextPhotoDialog({
    super.key,
    required this.title,
    required this.labels,
    required this.photoLabel,
    required this.projectId,
    required this.kind,
    this.maxPhotos = 5,
    this.okLabel = 'OK',
    this.photos,
  });
  final String title;
  final List<String> labels;
  final String photoLabel;
  final String projectId;

  /// Loại ảnh dự án: handover | payment | survey | progress.
  final String kind;
  final int maxPhotos;
  final String okLabel;

  /// Test truyền bộ điều khiển giả; mặc định tải qua ProjectPhotosRepository.
  final PhotoAttachController? photos;

  @override
  State<TextPhotoDialog> createState() => _TextPhotoDialogState();
}

class _TextPhotoDialogState extends State<TextPhotoDialog> {
  late final _fields = [for (final _ in widget.labels) TextEditingController()];
  late final _photos =
      widget.photos ??
      PhotoAttachController(
        max: widget.maxPhotos,
        tasks: getIt<BackgroundTasks>(),
        label: 'Tải ${widget.photoLabel.toLowerCase()}',
        upload: (f, onProgress, cancel) => getIt<ProjectPhotosRepository>().upload(
          widget.projectId,
          kind: widget.kind,
          bytes: f.bytes,
          filename: f.name,
          onProgress: onProgress,
          cancelToken: cancel,
        ),
      );

  @override
  void dispose() {
    for (final c in _fields) {
      c.dispose();
    }
    if (widget.photos == null) _photos.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, l) in widget.labels.indexed)
            TextField(
              controller: _fields[i],
              decoration: InputDecoration(labelText: l),
            ),
          const SizedBox(height: 12),
          PhotoAttachField(controller: _photos, addLabel: widget.photoLabel),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
      ListenableBuilder(
        listenable: _photos,
        builder: (_, _) => FilledButton(
          key: const Key('text-photo-ok'),
          onPressed: _photos.busy
              ? null
              : () => Navigator.pop(context, ([for (final c in _fields) c.text.trim()], _photos.ids)),
          child: Text(_photos.busy ? 'Đang tải ảnh…' : widget.okLabel),
        ),
      ),
    ],
  );
}
