import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/photos/project_photos_repository.dart';
import '../task/background_tasks.dart';
import 'upload_controller.dart';
import 'upload_widgets.dart';

/// Chọn ảnh từ máy (mặc định image_picker). Test truyền hàm giả.
typedef PickPhotos = Future<List<UploadFile>> Function(int limit);

Future<List<UploadFile>> pickWithImagePicker(int limit) async {
  final files = await ImagePicker().pickMultiImage(limit: limit, requestFullMetadata: true);
  return [for (final f in files.take(limit)) UploadFile(f.name, await f.readAsBytes())];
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

  /// Còn ảnh đang tải → chưa nên lưu bản ghi.
  bool get busy => uploads.busy;
  bool get full => items.length >= max;

  Future<void> addPhotos() async {
    final files = await pick(max - items.length);
    if (files.isEmpty) return;
    await uploads.start(files, label: '$label (${files.length})', success: (v) => 'Đã tải lên ${v.length} ảnh');
  }

  void remove(int itemId) {
    uploads.cancel(itemId);
    _removed.add(itemId);
    notifyListeners();
  }

  @override
  void dispose() {
    uploads
      ..removeListener(notifyListeners)
      ..cancelAll()
      ..dispose();
    super.dispose();
  }
}

/// Ô chọn ảnh đính kèm: các ảnh (vòng %, ✓, Thử lại, nút bỏ) + nút "Thêm ảnh".
class PhotoAttachField extends StatelessWidget {
  const PhotoAttachField({super.key, required this.controller, this.addLabel = 'Thêm ảnh', this.tileSize = 72});
  final PhotoAttachController controller;
  final String addLabel;
  final double tileSize;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final it in controller.items)
          Stack(
            clipBehavior: Clip.none,
            children: [
              UploadProgressTile(
                item: it,
                size: tileSize,
                onRetry: () => controller.uploads.retry(it.id, label: controller.label),
              ),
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
            ],
          ),
        if (!controller.full)
          OutlinedButton.icon(
            key: const Key('photo-add'),
            onPressed: controller.addPhotos,
            icon: const Icon(Icons.add_a_photo_outlined),
            label: Text(addLabel),
          ),
      ],
    ),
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
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final p in photos)
            InkWell(
              key: Key('thumb-${p.id}'),
              onTap: () => showDialog<void>(
                context: context,
                builder: (_) => Dialog(
                  child: InteractiveViewer(
                    child: Image.network(
                      p.url ?? p.thumbUrl,
                      errorBuilder: (_, _, _) =>
                          const Padding(padding: EdgeInsets.all(24), child: Text('Không tải được ảnh')),
                    ),
                  ),
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.network(
                  p.thumbUrl,
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      SizedBox(width: size, height: size, child: const Icon(Icons.broken_image_outlined)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
