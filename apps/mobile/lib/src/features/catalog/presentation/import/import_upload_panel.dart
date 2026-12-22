import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../common/common.dart';
import '../../domain/material_import.dart';
import 'ai_import_controller.dart';

/// C6 [5]: cho phép thay bộ chọn file trong test, giữ nguyên thứ tự và tên khi tải.
typedef PickImportFiles = Future<List<UploadFile>> Function();

/// C6 [5]: các định dạng được gateway chấp nhận.
Future<List<UploadFile>> pickImportFiles() async {
  final files = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['xlsx', 'csv', 'pdf', 'png', 'jpg', 'jpeg', 'heic'],
  );
  return [for (final f in files) UploadFile(f.name, await f.readAsBytes())];
}

/// C6 [5]: thẻ thu gọn được, vẫn xem được trạng thái khi bàn phím mở.
class ImportUploadPanel extends StatelessWidget {
  const ImportUploadPanel({
    super.key,
    required this.controller,
    required this.onClose,
    required this.onPick,
    this.onCamera,
  });
  final AiImportController controller;
  final VoidCallback onClose;
  final VoidCallback? onPick;

  /// C6 [5b]: chụp bảng giá giấy bằng camera (ảnh đi chung luồng tải, AI đọc thành bảng nháp).
  final VoidCallback? onCamera;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Container(
      margin: EdgeInsets.fromLTRB(12.w, 8.h, 12.w, 4.h),
      decoration: BoxDecoration(
        color: ColorName.white,
        borderRadius: BorderRadius.circular(18.r),
        border: Border.all(color: ColorName.primary.withValues(alpha: .22)),
        boxShadow: [
          BoxShadow(color: ColorName.primary.withValues(alpha: .07), blurRadius: 14, offset: const Offset(0, 4)),
        ],
      ),
      child: SingleChildScrollView(
        primary: false,
        padding: EdgeInsets.fromLTRB(14.w, 4.h, 10.w, 10.h),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.cloud_upload_outlined, color: ColorName.primary, size: 22.sp),
                SizedBox(width: 8.w),
                const Expanded(
                  child: AppText('Tải tài liệu', textAlign: TextAlign.left, fontSize: 16, fontWeight: FontWeight.w600),
                ),
                IconButton(
                  tooltip: 'Đóng bảng tải',
                  onPressed: onClose,
                  icon: Icon(Icons.close, size: 19.sp),
                ),
              ],
            ),
            if (c.files.value.isEmpty && c.visibleUploads.isEmpty)
              const AppText(
                'Chọn một hoặc nhiều bảng giá Excel, CSV, PDF hoặc ảnh.',
                fontSize: 13,
                height: 1.35,
                textColor: ColorName.gray55,
                textAlign: TextAlign.left,
              ),
            for (final item in c.visibleUploads)
              _FileLine(
                name: item.file.name,
                progress: item.progress,
                error: item.error,
                onRemove: item.error != null ? () => c.discard(item) : null,
                onRetry: item.error != null && c.canChangeFiles
                    ? () {
                        c.discard(item);
                        c.upload([item.file]);
                      }
                    : null,
              ),
            for (final f in c.files.value)
              _FileLine(
                key: ValueKey(f.id),
                name: f.name,
                reading: f.reading,
                error: f.status == ImportFileStatus.failed ? f.error ?? 'Không đọc được file' : null,
                onRetry: c.canChangeFiles && c.canRetry(f) && f.status == ImportFileStatus.failed
                    ? () => c.remove(f, retry: true)
                    : null,
                onRemove: c.canChangeFiles ? () => c.remove(f) : null,
              ),
            SizedBox(height: 8.h),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const Key('ai-pick-files'),
                style: FilledButton.styleFrom(backgroundColor: ColorName.primary),
                onPressed: onPick,
                icon: Icon(Icons.add, size: 18.sp),
                label: AppText(
                  c.files.value.isEmpty ? 'Chọn tài liệu' : 'Thêm tài liệu',
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  textColor: ColorName.white,
                ),
              ),
            ),
            if (onCamera != null) ...[
              SizedBox(height: 6.h),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const Key('ai-camera'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: ColorName.primary,
                    side: const BorderSide(color: ColorName.primary),
                  ),
                  onPressed: c.canChangeFiles ? onCamera : null,
                  icon: Icon(Icons.photo_camera_outlined, size: 18.sp),
                  label: const AppText(
                    'Chụp bảng giá giấy',
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    textColor: ColorName.primary,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// C6 [5]: tách phần đã gửi lên gateway khỏi tiến trình đọc bảng trên server.
class _FileLine extends StatelessWidget {
  const _FileLine({
    super.key,
    required this.name,
    this.progress,
    this.reading = false,
    this.error,
    this.onRemove,
    this.onRetry,
  });
  final String name;
  final double? progress;
  final bool reading;
  final String? error;
  final VoidCallback? onRemove;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final color = error == null ? ColorName.primary : Theme.of(context).colorScheme.error;
    final status = error != null
        ? 'Lỗi · $error'
        : progress != null
        ? 'Đang tải ${(progress! * 100).round()}%'
        : reading
        ? 'Đang đọc'
        : 'Xong';
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 5.h),
      child: Row(
        children: [
          Icon(
            error != null
                ? Icons.error_outline
                : reading || progress != null
                ? Icons.description_outlined
                : Icons.check_circle_outline,
            color: color,
            size: 20.sp,
          ),
          SizedBox(width: 9.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4.h,
              children: [
                AppText(name, fontSize: 13, fontWeight: FontWeight.w500, maxLines: 1, overflow: TextOverflow.ellipsis),
                AppText(status, fontSize: 12, height: 1.25, textAlign: TextAlign.left, textColor: color),
                if (progress != null && error == null)
                  LinearProgressIndicator(value: progress, color: ColorName.primary),
              ],
            ),
          ),
          if (onRetry != null)
            IconButton(tooltip: 'Thử lại $name', onPressed: onRetry, icon: const Icon(Icons.refresh)),
          if (onRemove != null)
            IconButton(tooltip: 'Xoá $name', onPressed: onRemove, icon: const Icon(Icons.delete_outline)),
        ],
      ),
    );
  }
}
