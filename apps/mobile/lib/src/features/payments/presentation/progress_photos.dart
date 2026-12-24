import 'package:flutter/cupertino.dart' show CupertinoAlertDialog, CupertinoDialogAction, showCupertinoDialog;
import 'package:flutter/material.dart';

import '../../../common/common.dart';
import '../../../core/photos/project_photos_repository.dart';
import '../data/payments_repository.dart';

typedef ProgressTag = ({int? lineIndex, String stage});

const stageLabels = {'before': 'Trước', 'during': 'Đang làm', 'after': 'Xong'};

/// F1 [2]: cùng bộ chọn cho cả lượt và khi sửa một ảnh.
class ProgressTagFields extends StatelessWidget {
  const ProgressTagFields({super.key, required this.jobs, required this.tag, required this.onChanged});

  final Map<int, String> jobs;
  final ProgressTag tag;
  final ValueChanged<ProgressTag> onChanged;

  @override
  Widget build(BuildContext context) => Column(children: [
    InputDecorator(
      decoration: const InputDecoration(labelText: 'Việc', isDense: true),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          key: const Key('progress-job'),
          isExpanded: true,
          isDense: true,
          value: tag.lineIndex ?? -1,
          items: [
            const DropdownMenuItem(value: -1, child: AppText('Ảnh chung')),
            for (final job in jobs.entries)
              DropdownMenuItem(
                value: job.key,
                child: AppText(job.value, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (value) => onChanged((lineIndex: value == -1 ? null : value, stage: tag.stage)),
        ),
      ),
    ),
    const SizedBox(height: 10),
    Row(children: [
      for (final stage in stageLabels.entries)
        Expanded(child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: AppButton(
            key: Key('stage-${stage.key}'),
            title: stage.value,
            height: 40,
            style: const AppButtonStyle(radius: 12),
            buttonType: stage.key == tag.stage ? ButtonType.normal : ButtonType.outline,
            onPressed: () => onChanged((lineIndex: tag.lineIndex, stage: stage.key)),
          ),
        )),
    ]),
  ]);
}

/// F1 [2]: sửa một ảnh, đóng trang dưới để bỏ thay đổi.
Future<ProgressTag?> editProgressPhoto(BuildContext context, UploadFile file, Map<int, String> jobs, ProgressTag tag) {
  return AppBottomSheet.show<ProgressTag>(
    context,
    builder: (context) => AppBottomSheet(
      title: 'Thông tin ảnh',
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: StatefulBuilder(builder: (context, refresh) => Column(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.memory(file.bytes, height: 140, errorBuilder: (_, _, _) => AppText(file.name)),
          ),
          const SizedBox(height: 16),
          ProgressTagFields(jobs: jobs, tag: tag, onChanged: (value) => refresh(() => tag = value)),
          const SizedBox(height: 16),
          AppButton(title: 'Áp dụng cho ảnh này', onPressed: () => Navigator.pop(context, tag)),
        ])),
      ),
    ),
  );
}

/// F1 [2]: hoãn chụp vẫn cho lưu tiến độ. Khi không có camera có thể chọn từ thư viện.
Future<bool?> askCompletionPhoto(BuildContext context, String job, {required bool hasCamera}) =>
    showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: AppText(hasCamera ? 'Chụp ảnh hoàn thành?' : 'Chọn ảnh hoàn thành?', fontWeight: FontWeight.w700),
        content: AppText(job),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(context, false), child: const AppText('Để sau')),
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context, true),
            child: AppText(hasCamera ? 'Chụp' : 'Chọn ảnh', textColor: ColorName.primary),
          ),
        ],
      ),
    );

/// F1 [2]: thợ và khách đều xem được ảnh theo việc, kể cả nhật ký chưa có nhãn.
class ProgressHistoryEntry extends StatelessWidget {
  const ProgressHistoryEntry({super.key, required this.entry, required this.jobs});

  final Json entry;
  final Map<int, String> jobs;

  @override
  Widget build(BuildContext context) {
    final date = entry['workDate'] ?? (entry['createdAt'] as String).substring(0, 10);
    final details = [
      for (final change in entry['changes'] as List)
        '${jobs[change['index']] ?? 'Hạng mục ${change['index'] + 1}'} → ${change['percent']}%',
      if ((entry['note'] as String? ?? '').isNotEmpty) entry['note'],
    ];
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AppText([
            DateTime.parse(date).localized,
            if (entry['workers'] != null) '${entry['workers']} thợ',
            'Chung ${entry['overallPct']}%',
          ].join(' · '), fontWeight: FontWeight.w600),
          if (details.isNotEmpty) AppText(details.join('\n'), padding: const EdgeInsets.only(top: 6), height: 1.35),
          for (final photo in (entry['photos'] as List? ?? const []).cast<Json>())
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(children: [
                PhotoThumbs(photos: [AttachedPhoto.fromJson(photo)]),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (stageLabels[photo['stage']] case final stage?)
                    AppText(stage, fontWeight: FontWeight.w600, textColor: ColorName.primary),
                  AppText(jobs[photo['lineIndex']] ?? 'Ảnh chung', height: 1.3),
                ])),
              ]),
            ),
        ]),
      ),
    );
  }
}
