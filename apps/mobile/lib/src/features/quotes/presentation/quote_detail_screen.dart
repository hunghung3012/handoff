import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:pull_down_button/pull_down_button.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/result/result.dart';
import '../../estimates/presentation/estimates_tab.dart' show surfaceLabel;
import '../data/quotes_repository.dart';
import 'quote_widgets.dart';

const _tierLabel = {'min': 'Thấp', 'median': 'Trung bình', 'max': 'Cao'};

/// Chi tiết báo giá (chép proposal_detail_page của app cũ): đầu trang ‹ + "Lưu" + ⋮, công tắc 2 tab
/// "Báo giá" (thợ sửa nháp: tên, lời giới thiệu, thời gian thi công, mức giá, bảo hành, hiệu lực, không bao gồm, ghi chú)
/// và "Khách xem" (bản trình bày như PDF). Khách chỉ có tab xem + Duyệt / Yêu cầu sửa / Từ chối.
/// Trạng thái đổi qua gateway (E3, E5); tiền là số estimator đã tính, màn chỉ chọn mức giá và hiển thị.
class QuoteDetailScreen extends StatefulWidget {
  const QuoteDetailScreen({
    super.key,
    required this.quote,
    required this.isContractor,
    this.repo,
    this.onChanged,
    this.onCreateChangeOrder,
  });

  final Json quote;
  final bool isContractor;
  final QuotesRepository? repo;

  /// Gọi sau mỗi lần đổi trạng thái (màn cha tải lại).
  final VoidCallback? onChanged;

  /// Báo giá đã duyệt: "Tạo phát sinh" (app cũ: Create change order).
  final VoidCallback? onCreateChangeOrder;

  @override
  State<QuoteDetailScreen> createState() => _QuoteDetailScreenState();
}

class _QuoteDetailScreenState extends State<QuoteDetailScreen> {
  late final _repo = widget.repo ?? getIt<QuotesRepository>();
  late Json _q = widget.quote;
  late bool _preview = !_canEdit;
  bool _busy = false;
  bool _dirty = false;

  final _title = TextEditingController();
  final _intro = TextEditingController();
  final _warranty = TextEditingController();
  final _valid = TextEditingController();
  final _exclusions = TextEditingController();
  final _notes = TextEditingController();
  String _start = '', _end = '';
  late String _tier;

  bool get _canEdit => widget.isContractor && _q['status'] == 'draft';
  Json get _terms => (_q['terms'] as Json?) ?? const {};

  @override
  void initState() {
    super.initState();
    _fill();
    for (final c in [_title, _intro, _warranty, _valid, _exclusions, _notes]) {
      c.addListener(_markDirty);
    }
  }

  @override
  void dispose() {
    for (final c in [_title, _intro, _warranty, _valid, _exclusions, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  void _markDirty() {
    if (!_dirty && _canEdit) setState(() => _dirty = true);
  }

  void _fill() {
    final t = _terms;
    _title.text = (t['title'] as String?) ?? '';
    _intro.text = (t['intro'] as String?) ?? '';
    _warranty.text = '${t['warrantyMonths'] ?? ''}';
    _valid.text = '${t['validDays'] ?? ''}';
    _exclusions.text = (t['exclusions'] as String?) ?? '';
    _notes.text = (t['notes'] as String?) ?? '';
    _start = (t['startDate'] as String?) ?? '';
    _end = (t['endDate'] as String?) ?? '';
    _tier = (_q['priceTier'] as String?) ?? 'median';
    _dirty = false;
  }

  void _set(Json q) => setState(() {
    _q = q;
    _fill();
    if (!_canEdit) _preview = true;
  });

  Future<bool> _run(Future<Result<Json>> call, String ok, {bool notify = true}) async {
    setState(() => _busy = true);
    final r = await call;
    if (!mounted) return false;
    setState(() => _busy = false);
    return r.when(
      ok: (q) {
        _set(q);
        context.toast(ok);
        if (notify) widget.onChanged?.call();
        return true;
      },
      err: (e) {
        context.toast(e.message);
        return false;
      },
    );
  }

  Future<bool> _save() => _run(
    _repo.update(
      _q['id'] as String,
      priceTier: _tier,
      terms: {
        'title': _title.text.trim(),
        'intro': _intro.text.trim(),
        'startDate': _start,
        'endDate': _end,
        'warrantyMonths': int.tryParse(_warranty.text) ?? _terms['warrantyMonths'],
        'validDays': int.tryParse(_valid.text) ?? _terms['validDays'],
        'exclusions': _exclusions.text,
        'notes': _notes.text,
      },
    ),
    'Đã lưu nháp',
    notify: false,
  );

  Future<void> _send() async {
    if (_dirty && !await _save()) return;
    var ok = false;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => AppCupertinoAlertDialog(
        title: 'Gửi báo giá cho khách?',
        content: 'Khách xem và duyệt được. Đã gửi thì không sửa nữa (sửa = lập version mới khi khách yêu cầu).',
        submitButtonTitle: 'Gửi',
        onSubmit: () => ok = true,
      ),
    );
    if (ok) await _run(_repo.send(_q['id'] as String), 'Đã gửi khách');
  }

  Future<void> _respond(String action, String title, String ok) async {
    final c = TextEditingController();
    String? note;
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: AppText(title, fontWeight: FontWeight.w700, fontSize: 18),
        content: Padding(
          padding: EdgeInsets.only(top: 12.h),
          child: CupertinoTextField(
            controller: c,
            maxLines: 3,
            placeholder: 'Ghi chú cho thợ (tuỳ chọn)',
            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
            decoration: BoxDecoration(color: ColorName.whiteEE, borderRadius: BorderRadius.circular(8.r)),
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx),
            child: const AppText('Huỷ', textColor: ColorName.gray77),
          ),
          CupertinoDialogAction(
            onPressed: () {
              note = c.text.trim();
              Navigator.pop(ctx);
            },
            child: const AppText('Gửi', textColor: ColorName.primary, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
    c.dispose();
    if (note == null) return;
    await _run(_repo.respond(_q['id'] as String, action, note: note!.isEmpty ? null : note), ok);
  }

  Future<void> _pickDate(bool start) async {
    final cur = DateTime.tryParse(start ? _start : _end) ?? DateTime.tryParse(_start) ?? DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: cur,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 3)),
    );
    if (d == null) return;
    final iso =
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    setState(() {
      start ? _start = iso : _end = iso;
      _dirty = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final st = _q['status'] as String;
    final id = _q['id'] as String;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        var leave = false;
        await showDialog<void>(
          context: context,
          builder: (_) => AppCupertinoAlertDialog(
            title: 'Bỏ thay đổi?',
            content: 'Các sửa đổi chưa lưu sẽ mất.',
            submitButtonTitle: 'Bỏ',
            onSubmit: () => leave = true,
          ),
        );
        if (leave && context.mounted) {
          setState(() => _dirty = false);
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppPageHeader(
          title: 'Báo giá v${_q['version']}',
          actions: [
            if (_canEdit)
              AppText(
                'Lưu',
                key: const Key('quote-save'),
                fontWeight: FontWeight.w500,
                textColor: _dirty && !_busy ? ColorName.primary : ColorName.gray55,
                ignorePointer: !(_dirty && !_busy),
                padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
                onTap: _save,
              ),
            PullDownButton(
              itemBuilder: (_) => [
                PullDownMenuItem(
                  onTap: () => downloadPdf(context, '/v1/quotes/$id/pdf', 'bao-gia-v${_q['version']}.pdf'),
                  title: 'Tải PDF',
                  icon: CupertinoIcons.doc,
                ),
                if (widget.isContractor && revisableQuote.contains(st))
                  PullDownMenuItem(
                    onTap: () => _run(_repo.revise(id), 'Đã lập version mới (nháp)'),
                    title: 'Lập version mới',
                    icon: CupertinoIcons.doc_on_doc,
                  ),
              ],
              buttonBuilder: (_, show) => AppCircleButton(
                key: const Key('quote-more'),
                icon: Icon(Icons.more_vert, color: Colors.black, size: 20.sp),
                onTap: show,
              ),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              if (widget.isContractor)
                Padding(
                  padding: EdgeInsets.fromLTRB(UIConst.horizontalPadding.w, 8.h, UIConst.horizontalPadding.w, 4.h),
                  child: _TabHeader(preview: _preview, onChange: (v) => setState(() => _preview = v)),
                ),
              Expanded(child: _preview ? _previewTab() : _editTab()),
              _bottomBar(st),
            ],
          ),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────
  // Tab "Báo giá" (thợ sửa nháp)
  // ─────────────────────────────────────────────────────────

  Widget _section(String title) => AppText(
    title,
    fontSize: 15,
    fontWeight: FontWeight.w700,
    textAlign: TextAlign.left,
    padding: EdgeInsets.only(top: 18.h, bottom: 8.h),
  );

  Widget _field(TextEditingController c, String hint, {int maxLines = 1, bool number = false, Key? key}) =>
      AppTextField(
        key: key,
        controller: c,
        hintText: hint,
        readOnly: !_canEdit,
        maxLines: maxLines,
        keyboardType: number ? TextInputType.number : null,
        borderRadius: BorderRadius.circular(12.r),
      );

  Widget _date(String label, String value, VoidCallback onTap, Key key) => Expanded(
    child: GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      onTap: _canEdit ? onTap : null,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
        decoration: BoxDecoration(color: ColorName.grayF3, borderRadius: BorderRadius.circular(12.r)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppText(label, fontSize: 12, textColor: ColorName.gray99),
            SizedBox(height: 4.h),
            Row(
              children: [
                Icon(CupertinoIcons.calendar, size: 16.sp, color: ColorName.gray77),
                SizedBox(width: 6.w),
                Flexible(
                  child: AppText(
                    value.isEmpty ? 'Chọn ngày' : dayVn(value),
                    fontWeight: FontWeight.w500,
                    maxLines: 1,
                    enableAutoResize: true,
                    textColor: value.isEmpty ? ColorName.grayAA : ColorName.black07,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  Widget _editTab() {
    final totals = (_q['totals'] as Json?)?['total'] as Json? ?? const {};
    return ListView(
      padding: EdgeInsets.symmetric(horizontal: UIConst.horizontalPadding.w, vertical: 8.h),
      children: [
        _field(_title, 'Tên báo giá, vd. Sơn lại phòng ngủ', key: const Key('quote-title')),
        _section('Lời giới thiệu'),
        _field(_intro, 'Lời nhắn gửi khách (in đầu báo giá)', maxLines: 4, key: const Key('quote-intro')),
        _section('Thời gian thi công dự kiến'),
        Row(
          children: [
            _date('Bắt đầu', _start, () => _pickDate(true), const Key('quote-start')),
            const SizedBox(width: UIConst.fieldGap),
            _date('Kết thúc', _end, () => _pickDate(false), const Key('quote-end')),
          ],
        ),
        _section('Phạm vi công việc'),
        _ScopeOfWork(lines: [for (final l in (_q['lines'] as List? ?? const [])) l as Json]),
        _section('Mức giá đưa khách'),
        Column(
          children: [
            for (final k in _tierLabel.keys)
              GestureDetector(
                key: Key('quote-tier-$k'),
                behavior: HitTestBehavior.opaque,
                onTap: _canEdit
                    ? () => setState(() {
                        _tier = k;
                        _dirty = true;
                      })
                    : null,
                child: Container(
                  margin: EdgeInsets.only(bottom: 8.h),
                  padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
                  decoration: BoxDecoration(
                    color: k == _tier ? ColorName.primary.withValues(alpha: 0.08) : Colors.white,
                    borderRadius: BorderRadius.circular(12.r),
                    border: Border.all(color: k == _tier ? ColorName.primary : ColorName.grayE8),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        k == _tier ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                        color: k == _tier ? ColorName.primary : ColorName.grayAA,
                        size: 20.sp,
                      ),
                      SizedBox(width: 10.w),
                      AppText(_tierLabel[k], fontWeight: FontWeight.w500, textAlign: TextAlign.left),
                      SizedBox(width: 10.w),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: AppText(
                            'VND ${((totals[k] as num?) ?? 0).toDouble().formattedPrice}',
                            fontWeight: FontWeight.w700,
                            maxLines: 1,
                            enableAutoResize: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [_section('Bảo hành (tháng)'), _field(_warranty, '12', number: true)],
              ),
            ),
            const SizedBox(width: UIConst.fieldGap),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [_section('Hiệu lực (ngày)'), _field(_valid, '15', number: true)],
              ),
            ),
          ],
        ),
        _section('Không bao gồm'),
        _field(_exclusions, 'Hạng mục không làm', maxLines: 3),
        _section('Thanh toán theo đợt'),
        _PaymentPlan(plan: [for (final p in (_terms['paymentPlan'] as List? ?? const [])) p as Json]),
        _section('Ghi chú'),
        _field(_notes, 'Ghi chú', maxLines: 3),
        SizedBox(height: 24.h),
      ],
    );
  }

  // ─────────────────────────────────────────────────────────
  // Tab "Khách xem" (bản trình bày như PDF)
  // ─────────────────────────────────────────────────────────

  Widget _previewTab() {
    final t = _terms;
    final tier = (_q['priceTier'] as String?) ?? 'median';
    final totals = (_q['totals'] as Json?) ?? const {};
    num m(String k) => ((totals[k] as Json?)?[tier] as num?) ?? 0;
    final start = dayVn(t['startDate'] as String?), end = dayVn(t['endDate'] as String?);
    Widget title(String s) => Padding(
      padding: EdgeInsets.only(top: 16.h, bottom: 6.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppText(s, fontWeight: FontWeight.bold, fontSize: 13, textAlign: TextAlign.left),
          SizedBox(height: 4.h),
          const Divider(height: 1, color: ColorName.whiteEE),
        ],
      ),
    );
    Widget body(String s) =>
        AppText(s, fontSize: 12, textColor: ColorName.black33, textAlign: TextAlign.left, maxLines: null);
    return ListView(
      padding: EdgeInsets.all(UIConst.horizontalPadding.w),
      children: [
        Container(
          padding: EdgeInsets.all(16.w),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12.r),
            border: Border.all(color: ColorName.grayE8),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, 4)),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_q['projectName'] != null)
                          AppText(
                            '${_q['projectName']}',
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            textAlign: TextAlign.left,
                          ),
                        AppText(
                          quoteTitle(_q),
                          fontSize: 12,
                          textColor: ColorName.gray55,
                          textAlign: TextAlign.left,
                          maxLines: 2,
                        ),
                      ],
                    ),
                  ),
                  AppText('BÁO GIÁ', fontSize: 24, fontWeight: FontWeight.w800, textColor: ColorName.primary),
                ],
              ),
              SizedBox(height: 10.h),
              AppText(
                [
                  'Phiên bản ${_q['version']}',
                  if (_q['sentAt'] != null) 'gửi ${dayVn(_q['sentAt'] as String?)}',
                  if (_q['validUntil'] != null) 'hiệu lực đến ${dayVn(_q['validUntil'] as String?)}',
                ].join(' · '),
                fontSize: 12,
                textColor: ColorName.gray77,
                textAlign: TextAlign.left,
              ),
              if (start.isNotEmpty)
                AppText(
                  end.isNotEmpty ? 'Thi công dự kiến: $start - $end' : 'Dự kiến khởi công: $start',
                  fontSize: 12,
                  textColor: ColorName.gray77,
                  textAlign: TextAlign.left,
                  padding: EdgeInsets.only(top: 4.h),
                ),
              if (((t['intro'] as String?) ?? '').isNotEmpty) ...[title('Lời giới thiệu'), body(t['intro'] as String)],
              title('Phạm vi công việc'),
              _ScopeOfWork(lines: [for (final l in (_q['lines'] as List? ?? const [])) l as Json], compact: true),
              SizedBox(height: 12.h),
              for (final (label, v, bold) in [
                ('Trước thuế', m('preTax'), false),
                ('VAT', m('vat'), false),
                ('Tổng cộng (mức ${_tierLabel[tier]!.toLowerCase()})', (_q['amountVnd'] as num?) ?? m('total'), true),
              ])
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 3.h),
                  child: Row(
                    children: [
                      Expanded(
                        child: AppText(
                          label,
                          fontSize: bold ? 16 : 14,
                          fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
                          textAlign: TextAlign.left,
                          maxLines: 2,
                        ),
                      ),
                      SizedBox(width: 8.w),
                      Flexible(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: AppText(
                            'VND ${v.toDouble().formattedPrice}',
                            fontSize: bold ? 16 : 14,
                            fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                            maxLines: 1,
                            enableAutoResize: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              title('Bảo hành'),
              body('${t['warrantyMonths'] ?? 0} tháng kể từ ngày bàn giao.'),
              if (((t['exclusions'] as String?) ?? '').isNotEmpty) ...[
                title('Không bao gồm'),
                body(t['exclusions'] as String),
              ],
              title('Thanh toán theo đợt'),
              _PaymentPlan(plan: [for (final p in (t['paymentPlan'] as List? ?? const [])) p as Json]),
              if (((t['notes'] as String?) ?? '').isNotEmpty) ...[title('Ghi chú'), body(t['notes'] as String)],
              if (_q['clientNote'] != null) ...[title('Khách ghi'), body('${_q['clientNote']}')],
              if (_q['snapshotHash'] != null)
                AppText(
                  'Khách đã duyệt · mã khoá ${(_q['snapshotHash'] as String).substring(0, 12)}',
                  fontSize: 11,
                  textColor: ColorName.gray99,
                  textAlign: TextAlign.left,
                  padding: EdgeInsets.only(top: 14.h),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _bottomBar(String st) {
    final buttons = <Widget>[
      if (_canEdit)
        AppButton(
          key: const Key('quote-send'),
          title: 'Gửi khách',
          height: 46,
          isLoading: _busy,
          onPressed: _busy ? null : _send,
        ),
      if (!widget.isContractor && st == 'sent') ...[
        AppButton(
          key: const Key('quote-approve'),
          title: 'Duyệt báo giá',
          height: 46,
          isLoading: _busy,
          onPressed: () => _respond('approve', 'Duyệt báo giá v${_q['version']}?', 'Đã duyệt'),
        ),
        SizedBox(height: 8.h),
        Row(
          children: [
            Expanded(
              child: AppButton(
                key: const Key('quote-revise-request'),
                title: 'Yêu cầu sửa',
                height: 40,
                buttonType: ButtonType.outline,
                onPressed: () => _respond('request-revision', 'Yêu cầu sửa', 'Đã gửi yêu cầu sửa'),
              ),
            ),
            SizedBox(width: 8.w),
            Expanded(
              child: AppButton(
                key: const Key('quote-reject'),
                title: 'Từ chối',
                height: 40,
                buttonType: ButtonType.outline,
                style: const AppButtonStyle(borderColor: Colors.red, textColor: Colors.red),
                onPressed: () => _respond('reject', 'Từ chối báo giá', 'Đã từ chối'),
              ),
            ),
          ],
        ),
      ],
      if (widget.isContractor && revisableQuote.contains(st))
        AppButton(
          key: const Key('quote-revise'),
          title: 'Lập version mới',
          height: 46,
          isLoading: _busy,
          onPressed: () => _run(_repo.revise(_q['id'] as String), 'Đã lập version mới (nháp)'),
        ),
      if (widget.isContractor && st == 'approved' && widget.onCreateChangeOrder != null)
        AppButton(
          key: const Key('quote-create-co'),
          title: 'Tạo phát sinh',
          height: 46,
          prefixIcon: const Icon(Icons.note_add_outlined, color: Colors.white, size: 18),
          onPressed: widget.onCreateChangeOrder,
        ),
    ];
    if (buttons.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: EdgeInsets.fromLTRB(16.w, 10.h, 16.w, 10.h),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: ColorName.whiteEE)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: buttons),
    );
  }
}

/// Công tắc 2 tab (app cũ: _ProposalTabHeader).
class _TabHeader extends StatelessWidget {
  const _TabHeader({required this.preview, required this.onChange});
  final bool preview;
  final ValueChanged<bool> onChange;

  Widget _btn(String title, bool selected, VoidCallback onTap, Key key) => Expanded(
    child: GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          boxShadow: selected
              ? [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 4, offset: const Offset(0, 2))]
              : null,
        ),
        child: AppText(
          title,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          textColor: selected ? ColorName.black07 : ColorName.gray77,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: ColorName.whiteEE,
      borderRadius: BorderRadius.circular(8),
      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 4, offset: const Offset(0, 4))],
    ),
    child: Row(
      children: [
        _btn('Báo giá', !preview, () => onChange(false), const Key('tab-edit')),
        _btn('Khách xem', preview, () => onChange(true), const Key('tab-preview')),
      ],
    ),
  );
}

/// Phạm vi công việc: dòng báo giá theo khu vực (app cũ: ScopeOfWork → work → item). Khối lượng, không đơn giá.
class _ScopeOfWork extends StatelessWidget {
  const _ScopeOfWork({required this.lines, this.compact = false});
  final List<Json> lines;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final byRoom = <String, List<Json>>{};
    for (final l in lines) {
      byRoom.putIfAbsent('${l['room']}', () => []).add(l);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final e in byRoom.entries) ...[
          AppText(
            e.key,
            fontWeight: FontWeight.w600,
            fontSize: compact ? 12 : 14,
            textAlign: TextAlign.left,
            padding: EdgeInsets.only(top: 6.h, bottom: 4.h),
          ),
          for (final l in e.value)
            Container(
              margin: EdgeInsets.only(bottom: 2.h),
              padding: EdgeInsets.symmetric(vertical: 8.h, horizontal: 12.w),
              color: compact ? Colors.transparent : ColorName.whiteEE,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AppText(
                          '${surfaceLabel[l['surface']] ?? l['surface']}: ${l['label'] ?? l['normName']}',
                          fontSize: compact ? 12 : 14,
                          fontWeight: FontWeight.w500,
                          textAlign: TextAlign.left,
                          maxLines: 2,
                        ),
                        for (final m in (l['materials'] as List? ?? const []).cast<Json>())
                          AppText(
                            'Vật liệu: ${m['name']}',
                            fontSize: 11,
                            textColor: ColorName.gray55,
                            textAlign: TextAlign.left,
                            maxLines: 2,
                          ),
                      ],
                    ),
                  ),
                  SizedBox(width: 8.w),
                  AppText('${l['quantity']} ${l['unit']}', fontSize: compact ? 12 : 13, textColor: ColorName.gray55),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

/// Lịch thanh toán (chỉ xem; % do thợ đặt khi lập, tiền từng đợt do estimator chia khi ký).
class _PaymentPlan extends StatelessWidget {
  const _PaymentPlan({required this.plan});
  final List<Json> plan;

  String _when(Json t) => switch (t['type']) {
    'signing' => 'khi ký hợp đồng',
    'progress' => 'khi đạt ${t['percent']}% khối lượng',
    'status' => switch (t['status']) {
      'acceptance' => 'khi nghiệm thu',
      'warranty' => 'khi bàn giao',
      'closed' => 'khi hết bảo hành',
      _ => '${t['status']}',
    },
    _ => '',
  };

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final p in plan)
        Padding(
          padding: EdgeInsets.symmetric(vertical: 4.h),
          child: Row(
            children: [
              Container(
                width: 6.w,
                height: 6.w,
                decoration: const BoxDecoration(color: ColorName.primary, shape: BoxShape.circle),
              ),
              SizedBox(width: 8.w),
              Expanded(
                child: AppText(
                  '${p['name']} (${_when(p['trigger'] as Json)})',
                  fontSize: 13,
                  textAlign: TextAlign.left,
                  maxLines: 2,
                ),
              ),
              AppText('${p['percent']}%', fontSize: 13, fontWeight: FontWeight.w700),
            ],
          ),
        ),
    ],
  );
}
