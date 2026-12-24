import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../core/photos/project_photos_repository.dart';
import '../../../gen/colors.gen.dart';
import '../../app_text.dart';
import 'ai_result_card.dart';

/// C5 [5]: lưới ảnh theo phòng. Màn gọi chịu trách nhiệm chọn nguồn và tải ảnh.
class AiPhotoPickerCard extends StatelessWidget {
  const AiPhotoPickerCard({
    super.key,
    required this.rooms,
    required this.onPick,
    required this.onUpload,
    this.selectedId,
  });

  final List<({String id, String name, List<AttachedPhoto> photos})> rooms;
  final ValueChanged<String> onPick;
  final ValueChanged<String> onUpload;
  final String? selectedId;

  @override
  Widget build(BuildContext context) => AiResultCard(
    title: 'Chọn ảnh phòng để vẽ lại',
    icon: Icons.photo_library_outlined,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8.h,
      children: [
        for (final room in rooms) ...[
          AppText(room.name, fontWeight: FontWeight.w600, fontSize: 14, textAlign: TextAlign.left),
          if (room.photos.isNotEmpty)
            LayoutBuilder(
              builder: (_, box) {
                final columns = (box.maxWidth / 88.w).floor().clamp(2, 6);
                final side = (box.maxWidth - (columns - 1) * 8.w) / columns;
                return Wrap(
                  spacing: 8.w,
                  runSpacing: 8.w,
                  children: [
                    for (final (i, p) in room.photos.indexed) _thumbnail(p, side, '${room.name}, ảnh ${i + 1}'),
                  ],
                );
              },
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: ValueKey('upload-${room.id}'),
              onPressed: () => onUpload(room.id),
              icon: Icon(room.photos.isEmpty ? Icons.add_a_photo_outlined : Icons.add, size: 18.sp),
              label: Text(room.photos.isEmpty ? 'Chụp / tải ảnh phòng' : 'Tải ảnh khác'),
            ),
          ),
        ],
      ],
    ),
  );

  Widget _thumbnail(AttachedPhoto photo, double side, String label) {
    final selected = selectedId == photo.id;
    return Semantics(
      label: label,
      button: true,
      selected: selected,
      child: GestureDetector(
        key: ValueKey('pick-${photo.id}'),
        onTap: () => onPick(photo.id),
        child: Container(
          width: side,
          height: side,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: ColorName.grayF3, borderRadius: BorderRadius.circular(12.r)),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12.r),
            border: Border.all(color: selected ? ColorName.primary : ColorName.grayE8, width: selected ? 3 : 1),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.network(
                photo.thumbUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined, color: ColorName.gray77),
              ),
              if (selected)
                Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: EdgeInsets.all(6.w),
                    child: CircleAvatar(
                      radius: 11.r,
                      backgroundColor: ColorName.primary,
                      child: Icon(Icons.check, size: 16.sp, color: ColorName.white),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
