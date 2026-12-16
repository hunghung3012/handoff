import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../common/common.dart';
import '../../core/di/injector.dart';
import '../../core/i18n/labels.dart';
import '../../core/photos/project_photos_repository.dart';
import '../../core/result/result.dart';
import '../estimates/presentation/estimates_tab.dart' show surfaceLabel;
import '../estimates/data/estimates_repository.dart';
import '../quotes/data/quotes_repository.dart' show QuotesRepository;
import '../rooms/data/rooms_repository.dart';
import '../rooms/domain/room.dart';
import 'change_orders_repository.dart';

/// Trang lập phát sinh (chép change_order_page của app cũ): ô lý do to, nút "+ Thêm dòng" và "Lấy từ báo giá đã ký"
/// (app cũ: chọn dòng từ estimate), danh sách dòng nền xám, ảnh hiện trạng, nút "Lưu nháp" ở đầu trang.
/// Chênh lệch tiền do estimator tính khi lưu (F3); trang không tính tiền. Trả về true khi đã lưu.
class ChangeOrderPage extends StatefulWidget {
  const ChangeOrderPage({super.key, required this.projectId, this.signedQuoteId});
  final String projectId;
  final String? signedQuoteId;

  @override
  State<ChangeOrderPage> createState() => _ChangeOrderPageState();
}

/// 1 dòng phát sinh đang lập.
class _Line {
  _Line({
    required this.add,
    required this.surface,
    required this.work,
    required this.workName,
    required this.quantity,
    this.roomId,
    this.room,
    this.unit = 'm²',
  });
  bool add;
  final String? roomId;
  final String? room;
  final String surface;
  final String work;
  final String workName;
  final String quantity;
  final String unit;

  Json toJson() => {
    'changeType': add ? 'add' : 'remove',
    'roomId': ?roomId,
    if (roomId == null && room != null) 'room': room,
    'surface': surface,
    'work': work,
    'quantity': quantity,
  };
}

class _ChangeOrderPageState extends State<ChangeOrderPage> {
  final _reason = TextEditingController();
  final _lines = <_Line>[];
  List<Room> _rooms = const [];
  List<Json> _works = const [];
  List<Json> _quoteLines = const [];
  bool _saving = false;

  late final _photos = PhotoAttachController(
    tasks: getIt<BackgroundTasks>(),
    label: 'Tải ảnh hiện trạng',
    upload: (f, onProgress, cancel) => getIt<ProjectPhotosRepository>().upload(
      widget.projectId,
      kind: 'survey',
      bytes: f.bytes,
      filename: f.name,
      onProgress: onProgress,
      cancelToken: cancel,
    ),
  );

  @override
  void initState() {
    super.initState();
    _reason.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _photos.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final (rooms, works) = await (
      getIt<RoomsRepository>().list(widget.projectId),
      getIt<EstimatesRepository>().catalog(widget.projectId),
    ).wait;
    final q = widget.signedQuoteId == null ? null : await getIt<QuotesRepository>().get(widget.signedQuoteId!);
    if (!mounted) return;
    setState(() {
      if (rooms case Ok(:final value)) _rooms = value;
      if (works case Ok(:final value)) _works = [for (final w in value['items'] as List) w as Json];
      if (q case Ok(:final value)) _quoteLines = [for (final l in value['lines'] as List? ?? const []) l as Json];
    });
  }

  bool get _canSave => !_saving && _lines.isNotEmpty && _reason.text.trim().isNotEmpty && !_photos.busy;

  Future<void> _save() async {
    setState(() => _saving = true);
    final r = await getIt<ChangeOrdersRepository>().create(widget.projectId, _reason.text.trim(), [
      for (final l in _lines) l.toJson(),
    ], photoIds: _photos.ids);
    if (!mounted) return;
    setState(() => _saving = false);
    r.when(
      ok: (_) {
        context.toast('Đã lưu nháp phát sinh');
        Navigator.of(context).pop(true);
      },
      err: (e) => context.toast(e.message),
    );
  }

  Future<void> _addLine() async {
    final l = await AppBottomSheet.show<_Line>(
      context,
      builder: (_) => _AddLineSheet(rooms: _rooms, works: _works),
    );
    if (l != null) setState(() => _lines.add(l));
  }

  /// App cũ: chọn dòng có sẵn từ estimate. Ở đây: dòng của báo giá đã ký (mặc định "Bớt" cả khối lượng).
  Future<void> _fromQuote() async {
    final picked = await AppBottomSheet.show<Json>(
      context,
      builder: (ctx) => AppBottomSheet(
        title: 'Dòng trong báo giá đã ký',
        child: ListView.separated(
          shrinkWrap: true,
          padding: EdgeInsets.all(16.w),
          itemCount: _quoteLines.length,
          separatorBuilder: (_, _) => SizedBox(height: 8.h),
          itemBuilder: (_, i) {
            final l = _quoteLines[i];
            return GestureDetector(
              key: Key('quote-line-$i'),
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.pop(ctx, l),
              child: Container(
                padding: EdgeInsets.all(14.r),
                decoration: BoxDecoration(
                  color: Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(12.r),
                  border: Border.all(color: Colors.grey.shade200),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: AppText(
                        '${l['room']} · ${surfaceLabel[l['surface']] ?? l['surface']} · ${l['label'] ?? l['normName']}',
                        fontWeight: FontWeight.w500,
                        textAlign: TextAlign.left,
                        maxLines: 2,
                      ),
                    ),
                    AppText('${l['quantity']} ${l['unit']}', fontSize: 13, textColor: ColorName.gray55),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
    if (picked == null) return;
    final room = _rooms.where((r) => r.name == picked['room']).firstOrNull;
    setState(
      () => _lines.add(
        _Line(
          add: false,
          roomId: room?.id,
          room: '${picked['room']}',
          surface: '${picked['surface']}',
          work: '${picked['work']}',
          workName: '${picked['label'] ?? picked['normName']}',
          quantity: '${picked['quantity']}',
          unit: '${picked['unit']}',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    appBar: AppPageHeader(
      title: 'Phát sinh mới',
      actions: [
        ListenableBuilder(
          listenable: _photos,
          builder: (_, _) => AppButton(
            key: const Key('co-save'),
            width: 100,
            height: 35,
            title: 'Lưu nháp',
            buttonType: ButtonType.outline,
            isLoading: _saving,
            isButtonDisabled: !_canSave,
            onPressed: _save,
          ),
        ),
      ],
    ),
    body: SafeArea(
      top: false,
      child: ListView(
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: UIConst.horizontalPadding.w, vertical: UIConst.verticalPadding.h),
            child: AppTextField(
              key: const Key('co-reason'),
              controller: _reason,
              hintText: 'Lý do phát sinh (bắt buộc)',
              fontSize: 20,
              fontWeight: FontWeight.w700,
              textColor: ColorName.black07,
              hintTextColor: ColorName.gray99,
              filled: false,
              isVisibleBorder: false,
              maxLines: 3,
            ),
          ),
          const Divider(color: ColorName.whiteEE, height: 1),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: UIConst.horizontalPadding.w, vertical: 12.h),
            child: Row(
              children: [
                Expanded(
                  child: AppButton(
                    key: const Key('co-add-line'),
                    height: 36,
                    spacing: 8,
                    prefixIcon: Icon(Icons.add, size: 20.sp, color: ColorName.primary),
                    buttonType: ButtonType.outline,
                    title: 'Thêm dòng',
                    isButtonDisabled: _works.isEmpty,
                    onPressed: _addLine,
                  ),
                ),
                if (_quoteLines.isNotEmpty) ...[
                  SizedBox(width: 8.w),
                  Expanded(
                    child: AppButton(
                      key: const Key('co-from-quote'),
                      height: 36,
                      spacing: 8,
                      prefixIcon: Icon(Icons.playlist_add_rounded, size: 20.sp, color: ColorName.primary),
                      buttonType: ButtonType.outline,
                      title: 'Từ báo giá',
                      onPressed: _fromQuote,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (_lines.isEmpty)
            AppText(
              'Chưa có dòng nào',
              textColor: ColorName.gray77,
              padding: EdgeInsets.symmetric(vertical: 24.h),
            )
          else
            for (final (i, l) in _lines.indexed)
              Container(
                key: Key('co-line-$i'),
                margin: EdgeInsets.fromLTRB(20.w, 0, 20.w, 2.h),
                padding: EdgeInsets.symmetric(vertical: 8.h).copyWith(left: 12.w),
                color: ColorName.whiteEE,
                child: Row(
                  children: [
                    GestureDetector(
                      key: Key('co-line-type-$i'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => l.add = !l.add),
                      child: Container(
                        padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 3.h),
                        decoration: BoxDecoration(
                          color: (l.add ? Colors.red : Colors.green).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20.r),
                        ),
                        child: AppText(
                          l.add ? 'Thêm' : 'Bớt',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          textColor: l.add ? Colors.red.shade700 : Colors.green.shade700,
                        ),
                      ),
                    ),
                    SizedBox(width: 10.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AppText(
                            '${l.room ?? 'Chung'} · ${surfaceLabel[l.surface] ?? l.surface} · ${l.workName}',
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            textAlign: TextAlign.left,
                            maxLines: 2,
                          ),
                          SizedBox(height: 2.h),
                          AppText(
                            '${l.quantity} ${l.unit}',
                            fontSize: 12,
                            textColor: ColorName.gray55,
                            textAlign: TextAlign.left,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: Key('co-line-remove-$i'),
                      icon: Icon(Icons.close, size: 18.sp, color: ColorName.gray55),
                      onPressed: () => setState(() => _lines.removeAt(i)),
                    ),
                  ],
                ),
              ),
          Padding(
            padding: EdgeInsets.all(UIConst.horizontalPadding.w),
            child: PhotoAttachField(controller: _photos, addLabel: 'Ảnh hiện trạng'),
          ),
          AppText(
            'Chênh lệch tiền do hệ thống tính theo định mức khi lưu; khách duyệt mới cộng vào hợp đồng.',
            fontSize: 12,
            textColor: ColorName.gray99,
            maxLines: 2,
            padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 8.h),
          ),
        ],
      ),
    ),
  );
}

/// Sheet thêm 1 dòng (app cũ: add_change_order_item_bottom_sheet): Thêm/Bớt, khu vực, công việc, khối lượng.
class _AddLineSheet extends StatefulWidget {
  const _AddLineSheet({required this.rooms, required this.works});
  final List<Room> rooms;
  final List<Json> works;

  @override
  State<_AddLineSheet> createState() => _AddLineSheetState();
}

class _AddLineSheetState extends State<_AddLineSheet> {
  bool _add = true;
  Room? _room;
  late Json _work = widget.works.first;
  final _qty = TextEditingController();

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  Widget _label(String t) => AppText(
    t,
    fontSize: 13,
    fontWeight: FontWeight.w600,
    textColor: ColorName.gray55,
    padding: EdgeInsets.only(top: 14.h, bottom: 6.h),
  );

  Widget _chip(String label, bool selected, VoidCallback onTap, {Key? key}) => GestureDetector(
    key: key,
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Container(
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
      decoration: BoxDecoration(
        color: selected ? ColorName.primary.withValues(alpha: 0.12) : Colors.transparent,
        borderRadius: BorderRadius.circular(20.r),
        border: Border.all(color: selected ? ColorName.primary : ColorName.grayCC, width: 1.5),
      ),
      child: AppText(
        label,
        fontSize: 13,
        fontWeight: FontWeight.w600,
        textColor: selected ? ColorName.primary : ColorName.gray77,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => AppBottomSheet(
    title: 'Thêm dòng',
    child: SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: 16.w),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _label('Loại'),
          Wrap(
            spacing: 8.w,
            children: [
              _chip('Thêm hạng mục', _add, () => setState(() => _add = true), key: const Key('line-add')),
              _chip('Bớt hạng mục', !_add, () => setState(() => _add = false), key: const Key('line-remove')),
            ],
          ),
          _label(L.area),
          Wrap(
            spacing: 8.w,
            runSpacing: 8.h,
            children: [
              _chip('Chung', _room == null, () => setState(() => _room = null)),
              for (final r in widget.rooms) _chip(r.name, _room == r, () => setState(() => _room = r)),
            ],
          ),
          _label('Công việc'),
          for (final w in widget.works)
            InkWell(
              onTap: () => setState(() => _work = w),
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 8.h),
                child: Row(
                  children: [
                    Icon(
                      w == _work ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                      color: w == _work ? ColorName.primary : ColorName.grayAA,
                      size: 20.sp,
                    ),
                    SizedBox(width: 10.w),
                    Expanded(
                      child: AppText(
                        '${surfaceLabel[w['surface']]}: ${w['label'] ?? w['normName']}',
                        textAlign: TextAlign.left,
                        maxLines: 2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          _label('Khối lượng (${_work['unit'] ?? 'm²'})'),
          AppTextField(
            key: const Key('line-qty'),
            controller: _qty,
            hintText: 'VD: 12.5',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            borderRadius: BorderRadius.circular(12.r),
          ),
          SizedBox(height: 16.h),
          AppButton(
            key: const Key('line-ok'),
            title: 'Thêm',
            onPressed: () {
              final q = _qty.text.trim().replaceAll(',', '.');
              if (double.tryParse(q) == null || double.parse(q) <= 0) return context.toast('Nhập khối lượng lớn hơn 0');
              Navigator.pop(
                context,
                _Line(
                  add: _add,
                  roomId: _room?.id,
                  room: _room?.name,
                  surface: '${_work['surface']}',
                  work: '${_work['work']}',
                  workName: '${_work['label'] ?? _work['normName']}',
                  quantity: q,
                  unit: '${_work['unit'] ?? 'm²'}',
                ),
              );
            },
          ),
        ],
      ),
    ),
  );
}
