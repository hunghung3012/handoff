part of 'quote_detail_screen.dart';

class _QuotePreview extends StatelessWidget {
  const _QuotePreview(this._q);
  final Json _q;

  @override
  Widget build(BuildContext context) {
    final t = (_q['terms'] as Json?) ?? const {};
    final tier = (_q['priceTier'] as String?) ?? 'median';
    final totals = (_q['totals'] as Json?) ?? const {};
    num m(String k) => ((totals[k] as Json?)?[tier] as num?) ?? 0;
    final start = dayVn(t['startDate'] as String?), end = dayVn(t['endDate'] as String?);
    final workDays = quoteWorkDays(t);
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
                  const SizedBox(width: 8),
                  Flexible(
                    child: AppText(
                      'BÁO GIÁ',
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      maxLines: 1,
                      enableAutoResize: true,
                      textColor: ColorName.primary,
                    ),
                  ),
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
              if (workDays != null) AppText('$workDays ngày làm', fontSize: 12, textColor: ColorName.gray77),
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
          if (e.key != 'Việc chung')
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
                          l['room'] == 'Việc chung'
                              ? workTitle(l['room'], l['surface'], l['label'] ?? l['normName'])
                              : '${surfaceLabel[l['surface']] ?? l['surface']}: ${unitLabel(l['label'] ?? l['normName'])}',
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
                  AppText(
                    '${l['quantity']} ${unitLabel(l['unit'])}',
                    fontSize: compact ? 12 : 13,
                    textColor: ColorName.gray55,
                  ),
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

Future<String?> _responseNote(BuildContext context, String title) async {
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
  return note;
}
