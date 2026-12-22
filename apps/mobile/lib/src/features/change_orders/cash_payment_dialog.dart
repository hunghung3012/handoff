import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../common/common.dart';
import '../../core/di/injector.dart';
import '../../core/photos/project_photos_repository.dart';
import '../../core/result/result.dart';
import 'change_orders_repository.dart';
import 'payment_amount_field.dart';

/// G4 [7]: thợ xác nhận số tiền mặt đã nhận cùng ghi chú hoặc ảnh bằng chứng.
class CashPaymentDialog extends StatefulWidget {
  const CashPaymentDialog({
    super.key,
    required this.projectId,
    required this.requestId,
    required this.remainingVnd,
    required this.repo,
  });

  final String projectId;
  final String requestId;
  final int remainingVnd;
  final ChangeOrdersRepository repo;

  @override
  State<CashPaymentDialog> createState() => _CashPaymentDialogState();
}

/// G4 [7]: giữ bằng chứng trong hộp khi gateway báo lỗi để thợ sửa và gửi lại.
class _CashPaymentDialogState extends State<CashPaymentDialog> {
  final _note = TextEditingController();
  late final _photos = PhotoAttachController(
    max: 5,
    tasks: getIt<BackgroundTasks>(),
    label: 'Tải ảnh nhận tiền mặt',
    upload: (file, progress, cancel) => getIt<ProjectPhotosRepository>().upload(
      widget.projectId,
      kind: 'payment',
      bytes: file.bytes,
      filename: file.name,
      onProgress: progress,
      cancelToken: cancel,
    ),
  );
  bool _full = true;
  int? _amount;
  bool _saving = false;
  bool _validate = false;
  String? _error;

  @override
  void dispose() {
    _photos.dispose();
    _note.dispose();
    super.dispose();
  }

  String? get _proofError {
    if (_photos.items.any((item) => item.status == UploadStatus.failed)) {
      return 'Hãy tải lại hoặc bỏ ảnh bị lỗi trước khi lưu';
    }
    if (_note.text.trim().isEmpty && _photos.ids.isEmpty) return 'Cần ghi chú hoặc ảnh';
    return null;
  }

  /// G4 [7]: chỉ gửi một lần khi số tiền hợp lệ và ảnh đã tải xong.
  Future<void> _save() async {
    if (_saving || _photos.busy || (!_full && _amount == null)) return;
    setState(() {
      _validate = true;
      _error = null;
    });
    if (_proofError != null) return;
    setState(() => _saving = true);
    final result = await widget.repo.recordCash(
      widget.requestId,
      full: _full,
      amountVnd: _amount,
      note: _note.text,
      photoIds: _photos.ids,
    );
    if (!mounted) return;
    switch (result) {
      case Ok():
        Navigator.pop(context, true);
      case Err(:final error):
        setState(() {
          _saving = false;
          _error = error.message;
        });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Dialog(
      insetPadding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 24.h),
      child: SingleChildScrollView(
        padding: EdgeInsets.all(20.r),
        child: AbsorbPointer(
          absorbing: _saving,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AppText('Đã nhận tiền mặt', fontSize: 18, fontWeight: FontWeight.w700),
              PaymentAmountField(
                label: 'Toàn bộ',
                remainingVnd: widget.remainingVnd,
                onChanged: (full, amount) => setState(() {
                  _full = full;
                  _amount = amount;
                  _error = null;
                }),
              ),
              SizedBox(height: 12.h),
              const AppText('Ghi chú hoặc đính kèm tối đa 5 ảnh', fontSize: 14, textAlign: TextAlign.left),
              SizedBox(height: 8.h),
              AppTextField(
                key: const Key('co-cash-note'),
                controller: _note,
                hintText: 'Ghi chú',
                minLines: 2,
                maxLines: 4,
                maxLength: 500,
                keyboardType: TextInputType.multiline,
                borderRadius: BorderRadius.circular(12.r),
                onChanged: (_) => setState(() => _error = null),
              ),
              SizedBox(height: 8.h),
              PhotoAttachField(controller: _photos),
              SizedBox(height: 12.h),
              ListenableBuilder(
                listenable: _photos,
                builder: (_, _) {
                  final error = _validate && !_photos.busy ? _proofError ?? _error : null;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (error != null) ...[
                        AppText(error, textColor: Colors.red.shade800, fontSize: 14),
                        SizedBox(height: 8.h),
                      ],
                      AppButton(
                        key: const Key('co-cash-save'),
                        title: 'Xác nhận',
                        isLoading: _saving,
                        isButtonDisabled: _saving || _photos.busy || (!_full && _amount == null),
                        onPressed: _save,
                      ),
                    ],
                  );
                },
              ),
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
            ],
          ),
        ),
      ),
    ),
  );
}
