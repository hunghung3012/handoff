import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:pull_down_button/pull_down_button.dart';

import '../../../common/common.dart';
import '../../../common/widgets/on_behalf_dialog.dart';
import '../../../core/di/injector.dart';
import '../../../core/network/api_client.dart';
import '../../../core/result/result.dart';
import '../../estimates/presentation/work_labels.dart';
import '../../estimates/data/estimates_repository.dart' show EstimatesRepository;
import '../../estimates/presentation/estimate_detail_screen.dart';
import '../../schedule/data/schedule_repository.dart';
import '../../schedule/domain/schedule.dart' show quoteWorkDays;
import '../../schedule/presentation/quote_schedule_draft.dart';
import '../../schedule/presentation/quote_schedule_editor.dart';
import '../data/quotes_repository.dart';
import 'quote_widgets.dart';

part 'quote_preview.dart';
part 'estimated_prices.dart';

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
    this.scheduleRepo,
    this.onChanged,
    this.onCreateChangeOrder,
  });

  final Json quote;
  final bool isContractor;
  final QuotesRepository? repo;
  final ScheduleRepository? scheduleRepo;

  /// Gọi sau mỗi lần đổi trạng thái (màn cha tải lại).
  final VoidCallback? onChanged;

  /// Báo giá đã duyệt: "Tạo phát sinh" (app cũ: Create change order).
  final VoidCallback? onCreateChangeOrder;

  @override
  State<QuoteDetailScreen> createState() => _QuoteDetailScreenState();
}

class _QuoteDetailScreenState extends State<QuoteDetailScreen> {
  late final _repo = widget.repo ?? getIt<QuotesRepository>();
  late final _scheduleRepo = widget.scheduleRepo ?? ScheduleRepository(getIt<ApiClient>());
  late final _schedule = QuoteScheduleDraft(() => _scheduleRepo, _markDirty);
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
    _schedule.dispose();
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
    _schedule.reset(_q['id'] as String, _start, _canEdit ? t['schedule'] as Json? : null);
    _tier = (_q['priceTier'] as String?) ?? 'median';
    _dirty = false;
  }

  void _set(Json q) => setState(() {
    final newVersion = _q['id'] != q['id'];
    _q = q;
    _fill();
    if (newVersion || !_canEdit) _preview = !_canEdit;
  });

  Future<bool> _run(Future<Result<Json>> call, String? ok, {bool notify = true, bool review = false}) async {
    setState(() => _busy = true);
    final r = await call;
    if (!mounted) return false;
    final estimate = review ? await _estimatedSnapshot(r, _q) : null;
    if (!mounted) return false;
    // F1 [4]: tranh chấp duyệt/sửa khác với yêu cầu xem lại giá ước tính.
    if (estimate == null && r is Err<Json> && r.error.status == 409) {
      context.toast(r.error.message);
      final latest = await _repo.get(_q['id'] as String);
      if (!mounted) return false;
      setState(() => _busy = false);
      latest.when(ok: _set, err: (e) => context.toast(e.message));
      widget.onChanged?.call();
      return false;
    }
    setState(() => _busy = false);
    if (estimate != null) {
      final retry = await _reviewPrices(context, estimate);
      if (!mounted || !retry) return false;
      return _run(_repo.send(_q['id'], acknowledgeEstimated: true), ok);
    }
    return r.when(
      ok: (q) {
        _set(q);
        if (ok != null) context.toast(ok);
        if (notify) widget.onChanged?.call();
        return true;
      },
      err: (e) {
        context.toast(e.message);
        return false;
      },
    );
  }

  /// F1 [8]: xoá số thợ của cấu hình đã lưu gửi null, nháp chưa lập lịch vẫn bỏ qua trường này.
  Json get _scheduleTerms => {
    'startDate': _start,
    'endDate': _end,
    if (_terms['schedule'] != null && _schedule.workers.text.isEmpty)
      'schedule': null
    else
      'schedule': ?_schedule.options?.toJson(),
  };

  Future<bool> _save() => _run(
    _repo.update(
      _q['id'] as String,
      priceTier: _tier,
      terms: {
        'title': _title.text.trim(),
        'intro': _intro.text.trim(),
        ..._scheduleTerms,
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
        content: 'Khách có thể xem và duyệt. Nếu sửa trước khi khách duyệt, bạn sẽ tạo bản nháp mới.',
        submitButtonTitle: 'Gửi',
        onSubmit: () => ok = true,
      ),
    );
    if (!ok || !mounted) return;
    await _run(_repo.send(_q['id']), 'Đã gửi khách', review: true);
  }

  /// F1 [4]: chỉ thu hồi sau khi thợ đồng ý, mở ngay phần sửa của nháp mới.
  Future<void> _reviseSent() async {
    var confirmed = false;
    await showDialog<void>(
      context: context,
      builder: (_) => AppCupertinoAlertDialog(
        title: 'Sửa báo giá đã gửi?',
        content: 'Bản đã gửi sẽ không duyệt được nữa.',
        submitButtonTitle: 'Sửa',
        onSubmit: () => confirmed = true,
      ),
    );
    if (!mounted || !confirmed) return;
    await _run(_repo.revise(_q['id'] as String), null);
  }

  Future<void> _respond(String action, String title, String ok) async {
    final note = await _responseNote(context, title);
    if (!mounted) return;
    if (note == null) return;
    await _run(_repo.respond(_q['id'] as String, action, note: note.isEmpty ? null : note), ok);
  }

  Future<void> _pickDate(bool start) async {
    final cur = DateTime.tryParse(start ? _start : _end) ?? DateTime.tryParse(_start) ?? DateTime.now();
    final first = DateTime.now().subtract(const Duration(days: 365));
    final last = DateTime.now().add(const Duration(days: 365 * 3));
    final d = await showDatePicker(
      context: context,
      initialDate: cur,
      firstDate: cur.isBefore(first) ? cur : first,
      lastDate: cur.isAfter(last) ? cur : last,
    );
    if (d == null || !mounted) return;
    final iso =
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    setState(() {
      start ? _start = iso : _end = iso;
      _dirty = true;
    });
    if (start) _schedule.startChanged(iso);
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
              Expanded(
                child: _preview
                    ? _QuotePreview(_canEdit ? {..._q, 'terms': {..._terms, ..._scheduleTerms}} : _q)
                    : _editTab(),
              ),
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
        if (_canEdit)
          QuoteScheduleEditor(
            draft: _schedule,
            onUseEnd: (date) => setState(() {
              _end = date;
              _dirty = true;
            }),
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

  Widget _bottomBar(String st) {
    final buttons = <Widget>[
      if (_q['onBehalf'] case final Json evidence) OnBehalfLabel(evidence),
      if (widget.isContractor && st == 'sent')
        Row(children: [
          Expanded(
            flex: 2,
            child: OnBehalfButton(
              key: const Key('quote-on-behalf'),
              projectId: _q['projectId'] as String,
              title: 'Khách đã duyệt',
              subject: 'Báo giá v${_q['version']}',
              disabled: _busy,
              onConfirm: (input) async {
                await _run(_repo.respond(_q['id'] as String, 'approve', onBehalf: input), 'Đã duyệt thay khách');
              },
            ),
          ),
          SizedBox(width: 8.w),
          Expanded(
            child: AppButton(
              key: const Key('quote-edit-sent'),
              title: 'Sửa',
              height: 42,
              buttonType: ButtonType.outline,
              isButtonDisabled: _busy,
              onPressed: _reviseSent,
            ),
          ),
        ]),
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
