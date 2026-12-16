import 'package:flutter/material.dart';

import 'upload_controller.dart';

String _size(int b) => b >= 1 << 20 ? '${(b / (1 << 20)).toStringAsFixed(1)} MB' : '${(b / 1024).ceil()} KB';

/// 1 ô ảnh đang tải: ảnh nhỏ cục bộ (hiện ngay khi chọn), vòng % + số %, ✓ khi xong, ⚠ + Thử lại khi lỗi, nút huỷ.
/// Ảnh trình duyệt không giải mã được (HEIC trên web) → hiện biểu tượng + tên file.
class UploadProgressTile<T> extends StatelessWidget {
  const UploadProgressTile({super.key, required this.item, this.onRetry, this.onCancel, this.size = 96});
  final UploadItem<T> item;
  final VoidCallback? onRetry;
  final VoidCallback? onCancel;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pct = (item.progress * 100).round();
    final Widget overlay = switch (item.status) {
      UploadStatus.queued => const _Badge(icon: Icons.schedule, text: 'Chờ'),
      UploadStatus.uploading => Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: size * 0.55,
            height: size * 0.55,
            child: CircularProgressIndicator(
              // Gửi xong 100% mà server chưa trả: quay liên tục ("đang xử lý").
              value: item.progress >= 1 ? null : item.progress,
              strokeWidth: 4,
              backgroundColor: Colors.white54,
            ),
          ),
          Text(
            item.progress >= 1 ? 'Xử lý' : '$pct%',
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, shadows: [Shadow(blurRadius: 3)]),
          ),
        ],
      ),
      UploadStatus.done => Icon(Icons.check_circle, color: Colors.green.shade400, size: size * 0.4),
      UploadStatus.failed => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.warning_amber_rounded, color: Colors.orange.shade300, size: size * 0.3),
          if (onRetry != null)
            TextButton(
              key: Key('upload-retry-${item.id}'),
              style: TextButton.styleFrom(foregroundColor: Colors.white, visualDensity: VisualDensity.compact),
              onPressed: onRetry,
              child: const Text('Thử lại'),
            ),
        ],
      ),
      UploadStatus.cancelled => const _Badge(icon: Icons.block, text: 'Đã huỷ'),
    };
    return Tooltip(
      message: '${item.file.name} · ${_size(item.file.size)}${item.error != null ? '\n${item.error}' : ''}',
      child: SizedBox(
        width: size,
        height: size,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.memory(
                item.file.bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => ColoredBox(
                  color: scheme.surfaceContainerHighest,
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          item.file.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 10),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Lớp tối để chữ / vòng % đọc được trên ảnh; ảnh đã xong thì mờ nhẹ.
              ColoredBox(color: item.status == UploadStatus.done ? Colors.black12 : Colors.black45),
              Center(child: overlay),
              // Thanh mảnh dưới đáy ô: % gửi của file này.
              if (item.status == UploadStatus.uploading)
                Align(
                  alignment: Alignment.bottomCenter,
                  child: LinearProgressIndicator(value: item.progress >= 1 ? null : item.progress, minHeight: 3),
                ),
              if (onCancel != null && item.active)
                Positioned(
                  top: 0,
                  right: 0,
                  child: IconButton(
                    key: Key('upload-cancel-${item.id}'),
                    tooltip: 'Huỷ',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close, size: 16, color: Colors.white),
                    onPressed: onCancel,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, color: Colors.white),
      Text(text, style: const TextStyle(color: Colors.white, fontSize: 12)),
    ],
  );
}

/// Danh sách ô ảnh + dòng tổng ("Đã tải 1/2 · 63%") + Huỷ tất cả. Tự cập nhật theo [controller].
class UploadProgressList<T> extends StatelessWidget {
  const UploadProgressList({super.key, required this.controller, required this.retryLabel, this.tileSize = 96});
  final UploadController<T> controller;

  /// Tên tác vụ khi bấm Thử lại 1 ảnh (hiện ở thanh trên cùng / thông báo).
  final String retryLabel;
  final double tileSize;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final items = controller.items;
      final live = items.where((i) => i.status != UploadStatus.cancelled).length;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  key: const Key('upload-summary'),
                  controller.busy
                      ? 'Đang tải ${controller.doneCount}/$live · ${(controller.progress * 100).round()}%'
                      : controller.failedCount > 0
                      ? 'Xong ${controller.doneCount}/$live · ${controller.failedCount} ảnh lỗi'
                      : 'Đã tải xong ${controller.doneCount}/$live',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              if (controller.busy) TextButton(onPressed: controller.cancelAll, child: const Text('Huỷ tất cả')),
            ],
          ),
          const SizedBox(height: 4),
          LinearProgressIndicator(value: controller.progress, minHeight: 4),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final it in items)
                UploadProgressTile<T>(
                  item: it,
                  size: tileSize,
                  onCancel: () => controller.cancel(it.id),
                  onRetry: () => controller.retry(it.id, label: retryLabel),
                ),
            ],
          ),
        ],
      );
    },
  );
}

/// Bảng tải ảnh dạng bottom sheet (không chặn): đóng lúc nào cũng được, việc tải vẫn chạy (thanh trên cùng).
Future<void> showUploadSheet<T>(
  BuildContext context,
  UploadController<T> controller, {
  required String title,
  required String retryLabel,
}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  builder: (ctx) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(ctx).textTheme.titleMedium),
          const SizedBox(height: 8),
          UploadProgressList<T>(controller: controller, retryLabel: retryLabel),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: ListenableBuilder(
              listenable: controller,
              builder: (_, _) => TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(controller.busy ? 'Ẩn (vẫn tải tiếp)' : 'Đóng'),
              ),
            ),
          ),
        ],
      ),
    ),
  ),
);
