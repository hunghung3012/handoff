import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:intl/intl.dart';

import '../../common/common.dart';
import '../../core/di/injector.dart';
import '../../core/photos/project_photos_repository.dart';
import '../estimates/data/estimates_repository.dart' show Json;
import 'change_orders_repository.dart';

/// G4 [5]: lập hoặc sửa một khoản thu thêm, chưa cộng vào hợp đồng cho tới khi thợ Xuất.
class ManualChangeOrderPage extends StatefulWidget {
  const ManualChangeOrderPage({super.key, required this.projectId, required this.repo, this.draft});

  final String projectId;
  final ChangeOrdersRepository repo;
  final Json? draft;

  @override
  State<ManualChangeOrderPage> createState() => _ManualChangeOrderPageState();
}

final _dong = NumberFormat.decimalPattern('vi_VN');

/// G4 [5]: nhóm hàng nghìn và giữ vị trí con trỏ theo số chữ số bên phải.
class _DongFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll('.', '');
    if (digits.isEmpty) return TextEditingValue.empty;
    if (!RegExp(r'^[0-9]+$').hasMatch(digits)) return oldValue;
    if (digits.length > 11) return newValue;
    final text = _dong.format(int.parse(digits));
    final cursor = newValue.selection.isValid ? newValue.selection.extentOffset : newValue.text.length;
    var right = newValue.text.substring(cursor).replaceAll('.', '').length;
    var offset = text.length;
    while (offset > 0 && right > 0) {
      if (text[--offset] != '.') right--;
    }
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}

/// G4 [5]: giữ ảnh đã lưu riêng với hàng đợi ảnh mới để sửa nháp không cần tải lại.
class _ManualChangeOrderPageState extends State<ManualChangeOrderPage> {
  late final _title = TextEditingController(text: widget.draft?['title'] as String?);
  late final _reason = TextEditingController(text: widget.draft?['reason'] as String?);
  late final _amount = TextEditingController(
    text: widget.draft == null ? '' : _dong.format(widget.draft!['deltaVnd'] as int),
  );
  late final _existing = AttachedPhoto.listFrom(widget.draft?['photos']);
  late final _keep = <String>{
    ...?(widget.draft?['photoIds'] as List?)?.cast<String>(),
    for (final photo in _existing) photo.id,
  };
  late final _photos = PhotoAttachController(
    tasks: getIt<BackgroundTasks>(),
    label: 'Tải ảnh phát sinh',
    pick: (limit) async {
      final left = limit - _keep.length;
      if (left <= 0) {
        context.toast('Mỗi phát sinh được đính kèm tối đa 10 ảnh');
        return [];
      }
      return pickWithImagePicker(left);
    },
    upload: (file, progress, cancel) => getIt<ProjectPhotosRepository>().upload(
      widget.projectId,
      kind: 'survey',
      bytes: file.bytes,
      filename: file.name,
      onProgress: progress,
      cancelToken: cancel,
    ),
  );
  bool _saving = false;
  bool _validate = false;

  int? get _amountVnd => int.tryParse(_amount.text.replaceAll('.', ''));

  String? get _amountError {
    final amount = _amountVnd;
    if (amount == null || amount <= 0) return 'Nhập số tiền lớn hơn 0 đ';
    if (amount > 10_000_000_000) return 'Số tiền tối đa là 10.000.000.000 đ';
    return null;
  }

  @override
  void dispose() {
    _photos.dispose();
    _title.dispose();
    _reason.dispose();
    _amount.dispose();
    super.dispose();
  }

  /// G4 [5]: kiểm tra nội dung và ảnh trước khi gửi toàn bộ nháp.
  Future<void> _save() async {
    if (_saving || _photos.busy) return;
    setState(() => _validate = true);
    if (_reason.text.trim().isEmpty || _amountError != null) return;
    if (_photos.items.any((item) => item.status == UploadStatus.failed)) {
      context.toast('Hãy tải lại hoặc bỏ ảnh bị lỗi trước khi lưu');
      return;
    }
    final draft = widget.draft;
    final save = draft == null ? widget.repo.createManual : widget.repo.updateManual;
    setState(() => _saving = true);
    final result = await save(
      draft == null ? widget.projectId : draft['id'] as String,
      title: _title.text.trim(),
      reason: _reason.text.trim(),
      amountVnd: _amountVnd!,
      photoIds: {..._keep, ..._photos.ids}.toList(),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    result.when(
      ok: (_) {
        context.toast('Đã lưu nháp phát sinh');
        Navigator.of(context).pop(true);
      },
      err: (e) => context.toast(e.message),
    );
  }

  Widget _label(String text) => AppText(
    text,
    fontWeight: FontWeight.w600,
    textAlign: TextAlign.left,
    padding: EdgeInsets.only(top: 18.h, bottom: 8.h),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: ColorName.white,
    appBar: AppPageHeader(
      title: widget.draft == null ? 'Nhập số tiền' : 'Sửa phát sinh',
      actions: [
        ListenableBuilder(
          listenable: _photos,
          builder: (_, _) => AppButton(
            key: const Key('co-manual-save'),
            title: 'Lưu nháp',
            width: 100,
            height: 35,
            isLoading: _saving,
            isButtonDisabled: _saving || _photos.busy,
            onPressed: _save,
          ),
        ),
      ],
    ),
    body: SafeArea(
      child: AbsorbPointer(
        absorbing: _saving,
        child: ListView(
          padding: tabListPadding(),
          children: [
            _label('Tiêu đề'),
            AppTextField(
              key: const Key('co-manual-title'),
              controller: _title,
              hintText: 'Không bắt buộc',
              maxLength: 200,
              textInputAction: TextInputAction.next,
              borderRadius: BorderRadius.circular(12.r),
            ),
            _label('Nội dung *'),
            AppTextField(
              key: const Key('co-manual-reason'),
              controller: _reason,
              hintText: 'Mô tả khoản phát sinh',
              minLines: 3,
              maxLines: 7,
              maxLength: 2000,
              keyboardType: TextInputType.multiline,
              borderRadius: BorderRadius.circular(12.r),
              onChanged: _validate ? (_) => setState(() {}) : null,
              errorText: _validate && _reason.text.trim().isEmpty ? 'Phát sinh phải có nội dung' : null,
            ),
            _label('Ảnh hiện trạng'),
            if (_keep.isNotEmpty)
              Wrap(
                spacing: 8.w,
                runSpacing: 8.h,
                children: [
                  for (final photo in _existing)
                    if (_keep.contains(photo.id))
                      Stack(
                        children: [
                          PhotoThumbs(photos: [photo], size: 72),
                          Positioned(
                            top: 0,
                            right: 0,
                            child: IconButton.filled(
                              tooltip: 'Bỏ ảnh',
                              icon: const Icon(Icons.close, size: 16),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => setState(() => _keep.remove(photo.id)),
                            ),
                          ),
                        ],
                      ),
                ],
              ),
            PhotoAttachField(controller: _photos, addLabel: 'Thêm ảnh'),
            _label('Số tiền *'),
            AppTextField(
              key: const Key('co-manual-amount'),
              controller: _amount,
              hintText: '1.500.000',
              fontSize: 20,
              fontWeight: FontWeight.w700,
              keyboardType: TextInputType.number,
              inputFormatters: [_DongFormatter()],
              suffix: const AppText(
                'đ',
                fontSize: 18,
                fontWeight: FontWeight.w600,
                padding: EdgeInsets.only(right: 16),
              ),
              borderRadius: BorderRadius.circular(12.r),
              onChanged: _validate ? (_) => setState(() {}) : null,
              errorText: _validate ? _amountError : null,
            ),
            AppText(
              'Tổng tiền khách trả, đã gồm VAT nếu có.',
              textColor: ColorName.gray77,
              fontSize: 13,
              textAlign: TextAlign.left,
              padding: EdgeInsets.only(top: 8.h),
            ),
          ],
        ),
      ),
    ),
  );
}
