import 'package:flutter/material.dart';

import '../../../common/common.dart';
import '../../../core/photos/project_photos_repository.dart';
import '../../payments/data/payments_repository.dart';
import '../domain/schedule.dart';
import '../domain/schedule_geometry.dart';
import 'progress_photos.dart';

/// F1 [8]: xếp theo ngày làm rồi thời điểm ghi. Giữ thứ tự ảnh trong cùng lượt.
List<({String day, Json photo})> taskPhotos(ScheduleTask task, List<Json> history) {
  final sorted = history.toList()
    ..sort((a, b) {
      final day = journalDate(a).compareTo(journalDate(b));
      return day != 0 ? day : (a['createdAt'] ?? '').compareTo(b['createdAt'] ?? '');
    });
  return [
    for (final entry in sorted)
      for (final photo in (entry['photos'] as List? ?? []).cast<Json>())
        if (task.kind == 'line'
            ? task.lineIndex != null && photo['lineIndex'] == task.lineIndex
            : task.id != null && photo['taskId'] == task.id)
          (day: journalDate(entry), photo: photo),
  ];
}

/// F1 [8]: xem một thanh, so ảnh Trước đầu tiên với ảnh Xong cuối cùng.
class TaskSheet extends StatelessWidget {
  const TaskSheet({super.key, required this.task, required this.history});
  final ScheduleTask task;
  final List<Json> history;

  Widget _image(Json photo) => Image.network(
    photo['url'] ?? photo['thumbUrl'],
    fit: BoxFit.cover,
    errorBuilder: (_, _, _) => const Center(child: Icon(Icons.broken_image_outlined)),
  );

  @override
  Widget build(BuildContext context) {
    final photos = taskPhotos(task, history);
    final first = photos.where((p) => p.photo['stage'] == 'before').firstOrNull;
    final last = photos.where((p) => p.photo['stage'] == 'after').lastOrNull;
    return AppBottomSheet(
      title: 'Chi tiết việc',
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppText(task.name, fontWeight: FontWeight.bold, textAlign: TextAlign.left),
            AppText(
              '${ScheduleGeometry.label(DateTime.parse(task.start))} – ${ScheduleGeometry.label(DateTime.parse(task.end))}',
              padding: const EdgeInsets.symmetric(vertical: 8),
              textAlign: TextAlign.left,
            ),
            AppText(
              task.kind == 'line'
                  ? '${task.workers} thợ · ${task.percent.round()}%'
                  : '${task.workers} thợ · ${task.done ? 'Xong' : 'Chưa xong'}',
              fontWeight: FontWeight.w600,
              textAlign: TextAlign.left,
            ),
            const SizedBox(height: 12),
            if (first != null && last != null)
              BeforeAfterSlider(
                before: _image(first.photo),
                after: _image(last.photo),
                afterLabel: 'Xong',
                aspectRatio: 4 / 3,
              ),
            if (photos.isEmpty) const AppText('Chưa có ảnh của việc này.', textAlign: TextAlign.left),
            for (final p in photos)
              Row(
                children: [
                  PhotoThumbs(photos: [AttachedPhoto.fromJson(p.photo)]),
                  const SizedBox(width: 12),
                  Expanded(
                    child: AppText(
                      [ScheduleGeometry.label(DateTime.parse(p.day)), ?stageLabels[p.photo['stage']]].join(' · '),
                      textAlign: TextAlign.left,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
