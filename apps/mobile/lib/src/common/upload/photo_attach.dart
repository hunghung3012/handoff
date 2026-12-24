import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/photos/project_photos_repository.dart';
import '../extension/context_x.dart';
import '../task/background_tasks.dart';
import 'camera_available.dart' if (dart.library.js_interop) 'camera_available_web.dart';
import 'upload_controller.dart';
import 'upload_widgets.dart';

/// Chọn ảnh từ máy (mặc định image_picker). Test truyền hàm giả.
typedef PickPhotos = Future<List<UploadFile>> Function(int limit);

/// F1 [4]: dùng chung cách dò camera cho nhật ký và hộp xác nhận thay.
mixin CameraAttachment<T extends StatefulWidget> on State<T> {
  PickPhotos? cameraPicker;

  Future<void> initCamera(PickPhotos? picker) async {
    cameraPicker = picker;
    if (picker == null && await cameraAvailable() && mounted) {
      setState(() => cameraPicker = pickWithCamera);
    }
  }
}

Future<List<UploadFile>> pickWithImagePicker(int limit) async {
  final files = await ImagePicker().pickMultiImage(limit: limit, requestFullMetadata: true);
  return [for (final f in files.take(limit)) UploadFile(f.name, await f.readAsBytes())];
}

/// F1 [2]: mỗi lần mở máy ảnh nhận tối đa một tấm.
Future<List<UploadFile>> pickWithCamera(int limit) async {
  final file = await ImagePicker().pickImage(source: ImageSource.camera);
  return file == null ? [] : [UploadFile(file.name, await file.readAsBytes())];
}

/// Ảnh đính kèm 1 bản ghi (ảnh tiến độ, ảnh lỗi, ảnh đã sửa…): chọn → tải ngay lên (UploadController: % từng ảnh,
/// huỷ, thử lại, thanh trên cùng) → giữ id ảnh để gửi kèm bản ghi. Bỏ 1 ảnh đã tải = không gửi id đó.
class PhotoAttachController extends ChangeNotifier {
  PhotoAttachController({
    required UploadOne<AttachedPhoto> upload,
    required BackgroundTasks tasks,
    this.max = 10,
    this.label = 'Tải ảnh',
    this.pick = pickWithImagePicker,
  }) : uploads = UploadController<AttachedPhoto>(upload: upload, tasks: tasks) {
    uploads.addListener(notifyListeners);
  }

  final UploadController<AttachedPhoto> uploads;
  final int max;
  final String label;
  final PickPhotos pick;
  final Set<int> _removed = {};
  bool _disposed = false;
  bool _picking = false;
  bool _captured = false;

  /// Ô đang hiện (bỏ ảnh đã huỷ / đã bỏ).
  List<UploadItem<AttachedPhoto>> get items => [
        for (final i in uploads.items)
          if (i.status != UploadStatus.cancelled && !_removed.contains(i.id)) i,
      ];

  /// Id ảnh đã tải xong, theo thứ tự chọn: gửi kèm bản ghi.
  List<String> get ids => [
        for (final i in items)
          if (i.status == UploadStatus.done) (i.result as AttachedPhoto).id,
      ];

  /// Còn chọn hoặc tải ảnh thì chưa lưu bản ghi.
  bool get busy => _picking || uploads.busy;
  bool get full => items.length >= max;

  Future<void> addPhotos() async {
    await _add(pick, max - items.length);
  }

  /// F1 [2]: trả id cục bộ để gắn nhãn ngay cả khi ảnh cần tải lại.
  Future<int?> _add(PickPhotos picker, int limit, {bool camera = false}) async {
    if (_picking || full || _disposed) return null;
    _picking = true;
    notifyListeners();
    final List<UploadFile> files;
    try {
      files = (await picker(limit)).take(limit).toList();
    } finally {
      _picking = false;
      if (!_disposed) notifyListeners();
    }
    if (files.isEmpty || _disposed) return null;
    if (camera) _captured = true;
    final pending = uploads.start(files, label: '$label (${files.length})', success: (v) => 'Đã tải lên ${v.length} ảnh');
    final id = uploads.items.last.id;
    await pending;
    return id;
  }

  /// F1 [2]: lỗi quyền không làm mất ảnh đã tải hoặc khoá nút chọn ảnh.
  Future<int?> pickForAttachment(BuildContext context, {PickPhotos? camera, bool single = false}) async {
    try {
      return await _add(camera ?? pick, camera != null || single ? 1 : max - items.length, camera: camera != null);
    } on PlatformException catch (e) {
      if (!context.mounted) return null;
      final source = camera == null ? 'thư viện ảnh' : 'máy ảnh';
      context.toast(e.code.contains('denied') || e.code.contains('restricted')
          ? 'Chưa được phép dùng $source. Hãy cấp quyền trong cài đặt.'
          : 'Không mở được $source. ${e.message ?? e.code}');
      return null;
    }
  }

  void remove(int itemId) {
    uploads.cancel(itemId);
    _removed.add(itemId);
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    uploads
      ..removeListener(notifyListeners)
      ..cancelAll()
      ..dispose();
    super.dispose();
  }
}

/// F1 [2]: bật chụp và sửa từng ảnh khi màn gọi truyền callback tương ứng.
class PhotoAttachField extends StatelessWidget {
  const PhotoAttachField({
    super.key, required this.controller, String? addLabel, this.tileSize = 72,
    this.camera, this.onPhotoTap, this.caption,
  }) : addLabel = addLabel ?? (camera == null ? 'Thêm ảnh' : 'Chọn ảnh');
  final PhotoAttachController controller;
  final String addLabel;
  final double tileSize;
  final PickPhotos? camera;
  final ValueChanged<int>? onPhotoTap;
  final Widget Function(int id)? caption;

  Widget _tile(UploadItem<AttachedPhoto> item) {
    final tile = UploadProgressTile(
      item: item,
      size: tileSize,
      onRetry: () => controller.uploads.retry(item.id, label: controller.label),
    );
    if (onPhotoTap == null && caption == null) return tile;
    return GestureDetector(
      key: Key('photo-item-${item.id}'),
      onTap: onPhotoTap == null ? null : () => onPhotoTap!(item.id),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        tile,
        if (caption != null) SizedBox(width: tileSize, child: caption!(item.id)),
      ]),
    );
  }

  Widget _buttons(BuildContext context) {
    final gallery = OutlinedButton.icon(
      key: const Key('photo-add'),
      onPressed: controller._picking ? null : () => controller.pickForAttachment(context),
      icon: Icon(camera == null ? Icons.add_a_photo_outlined : Icons.photo_library_outlined),
      label: Text(addLabel),
    );
    if (camera == null) return gallery;
    return Wrap(spacing: 8, runSpacing: 4, children: [
      OutlinedButton.icon(
        key: const Key('photo-camera'),
        onPressed: controller._picking ? null : () => controller.pickForAttachment(context, camera: camera),
        icon: const Icon(Icons.camera_alt_outlined),
        label: Text(controller._captured ? 'Chụp tiếp' : 'Chụp ảnh'),
      ),
      gallery,
    ]);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) => Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final it in controller.items)
            Stack(clipBehavior: Clip.none, children: [
              _tile(it),
              Positioned(
                right: -8,
                top: -8,
                child: IconButton(
                  key: Key('photo-remove-${it.id}'),
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Bỏ ảnh',
                  icon: const Icon(Icons.cancel, size: 20),
                  onPressed: () => controller.remove(it.id),
                ),
              ),
            ]),
          if (!controller.full) _buttons(context),
        ]),
      );
}

/// Dải ảnh thu nhỏ đã lưu; bấm để xem ảnh gốc.
class PhotoThumbs extends StatelessWidget {
  const PhotoThumbs({super.key, required this.photos, this.size = 56});
  final List<AttachedPhoto> photos;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (photos.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(spacing: 6, runSpacing: 6, children: [
        for (final p in photos)
          InkWell(
            key: Key('thumb-${p.id}'),
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => Dialog(
                child: InteractiveViewer(
                  child: Image.network(p.url ?? p.thumbUrl,
                      errorBuilder: (_, _, _) => const Padding(padding: EdgeInsets.all(24), child: Text('Không tải được ảnh'))),
                ),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.network(p.thumbUrl, width: size, height: size, fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => SizedBox(width: size, height: size, child: const Icon(Icons.broken_image_outlined))),
            ),
          ),
      ]),
    );
  }
}
