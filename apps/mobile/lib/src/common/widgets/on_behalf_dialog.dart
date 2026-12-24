import 'package:flutter/material.dart';

import '../../core/di/injector.dart';
import '../../core/photos/project_photos_repository.dart';
import '../common.dart';

/// F1 [4]: chỉ thợ mở hộp này. Mỗi lần xác nhận gửi đúng một yêu cầu.
class OnBehalfButton extends StatefulWidget {
  const OnBehalfButton({
    super.key,
    required this.projectId,
    required this.title,
    required this.subject,
    required this.onConfirm,
    this.payment = false,
    this.disabled = false,
  });

  final String projectId;
  final String title;
  final String subject;
  final Future<void> Function(Map<String, dynamic>) onConfirm;
  final bool payment;
  final bool disabled;

  @override
  State<OnBehalfButton> createState() => _OnBehalfButtonState();
}

class _OnBehalfButtonState extends State<OnBehalfButton> {
  bool _sending = false;

  Future<void> _open() async {
    final input = await AppBottomSheet.show<Map<String, dynamic>>(
      context,
      builder: (_) => OnBehalfDialog(
        projectId: widget.projectId,
        subject: widget.subject,
        title: widget.title,
        payment: widget.payment,
      ),
    );
    if (input == null || !mounted) return;
    setState(() => _sending = true);
    try {
      await widget.onConfirm(input);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppButton(
    title: widget.title,
    buttonType: ButtonType.outline,
    height: 42,
    isButtonDisabled: widget.disabled || _sending,
    isLoading: _sending,
    onPressed: _open,
  );
}

/// F1 [4]: ngày đồng ý theo giờ Việt Nam, ghi chú và tối đa 10 ảnh đã tải xong.
class OnBehalfDialog extends StatefulWidget {
  const OnBehalfDialog({
    super.key,
    required this.projectId,
    required this.subject,
    required this.title,
    this.payment = false,
    this.camera,
    this.pick = pickWithImagePicker,
  });

  final String projectId;
  final String subject;
  final String title;
  final bool payment;
  final PickPhotos? camera;
  final PickPhotos pick;

  @override
  State<OnBehalfDialog> createState() => _OnBehalfDialogState();
}

class _OnBehalfDialogState extends State<OnBehalfDialog> with CameraAttachment {
  final _note = TextEditingController();
  DateTime get _today {
    final now = DateTime.now().toUtc().add(const Duration(hours: 7));
    return DateTime(now.year, now.month, now.day);
  }

  late DateTime _date = _today;
  late final _photos = PhotoAttachController(
    tasks: getIt<BackgroundTasks>(),
    pick: widget.pick,
    label: 'Tải ảnh xác nhận',
    upload: (file, progress, cancel) => getIt<ProjectPhotosRepository>().upload(
      widget.projectId,
      kind: widget.payment ? 'payment' : 'handover',
      bytes: file.bytes,
      filename: file.name,
      onProgress: progress,
      cancelToken: cancel,
    ),
  );

  @override
  void initState() {
    super.initState();
    initCamera(widget.camera);
  }

  @override
  void dispose() {
    _note.dispose();
    _photos.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(1),
      lastDate: _today,
      helpText: 'Ngày khách đồng ý',
    );
    if (mounted && date != null) setState(() => _date = date);
  }

  void _submit() {
    final note = _note.text.trim();
    Navigator.pop<Map<String, dynamic>>(context, {
      'confirmedOn': _date.toIso8601String().substring(0, 10),
      if (note.isNotEmpty) 'note': note,
      if (_photos.ids.isNotEmpty) 'photoIds': _photos.ids,
    });
  }

  @override
  Widget build(BuildContext context) => AppBottomSheet(
    title: 'Thợ xác nhận thay',
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppText(widget.subject, fontWeight: FontWeight.w600, textAlign: TextAlign.left),
          const SizedBox(height: 16),
          InkWell(
            key: const Key('on-behalf-date'),
            onTap: _pickDate,
            child: InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Ngày khách đồng ý',
                prefixIcon: Icon(Icons.calendar_today_outlined, size: 18),
              ),
              child: AppText(_date.localized, textAlign: TextAlign.left),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('on-behalf-note'),
            controller: _note,
            minLines: 2,
            maxLines: 4,
            maxLength: 2000,
            decoration: const InputDecoration(
              labelText: 'Ghi chú (không bắt buộc)',
              counterStyle: TextStyle(fontSize: 11, color: ColorName.gray99),
            ),
          ),
          const AppText('Ảnh bằng chứng (không bắt buộc)', textColor: ColorName.gray55, textAlign: TextAlign.left),
          const SizedBox(height: 8),
          PhotoAttachField(controller: _photos, camera: cameraPicker, addLabel: 'Chọn ảnh'),
          const SizedBox(height: 16),
          ListenableBuilder(
            listenable: _photos,
            builder: (_, _) {
              final failed = _photos.items.any((item) => item.status == UploadStatus.failed);
              return Column(
                children: [
                  if (failed) const AppText('Hãy thử tải lại hoặc bỏ ảnh bị lỗi.', textColor: Colors.red),
                  AppButton(
                    key: const Key('on-behalf-submit'),
                    title: widget.title,
                    isButtonDisabled: _photos.busy || failed,
                    onPressed: _submit,
                  ),
                ],
              );
            },
          ),
        ],
      ),
    ),
  );
}

/// F1 [4]: thợ và khách cùng xem ngày khách đồng ý, ghi chú và ảnh bằng chứng.
class OnBehalfLabel extends StatelessWidget {
  const OnBehalfLabel(this.evidence, {super.key});
  final Map<String, dynamic> evidence;

  @override
  Widget build(BuildContext context) {
    final day = DateTime.parse(evidence['confirmedOn'] as String).localized;
    final note = (evidence['note'] as String?)?.trim() ?? '';
    final photos = AttachedPhoto.listFrom(evidence['photos']);
    return InkWell(
      onTap: () => AppBottomSheet.show<void>(
        context,
        builder: (_) => AppBottomSheet(
          title: 'Thợ xác nhận thay',
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppText('Khách đồng ý ngày $day', fontWeight: FontWeight.w600, textAlign: TextAlign.left),
                const SizedBox(height: 12),
                AppText(
                  note.isEmpty ? 'Không có ghi chú' : note,
                  textColor: ColorName.gray55,
                  textAlign: TextAlign.left,
                ),
                if (photos.isNotEmpty) PhotoThumbs(photos: photos),
              ],
            ),
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            const Icon(Icons.fact_check_outlined, color: ColorName.primary, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: AppText(
                'Thợ xác nhận thay, khách đồng ý ngày $day',
                fontSize: 13,
                textColor: ColorName.primary,
                textAlign: TextAlign.left,
              ),
            ),
            const Icon(Icons.chevron_right, color: ColorName.primary, size: 18),
          ],
        ),
      ),
    );
  }
}
