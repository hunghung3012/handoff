import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../common/common.dart';
import '../../core/di/injector.dart';
import '../../core/photos/project_photos_repository.dart';
import '../estimates/presentation/estimates_tab.dart' show surfaceLabel;
import 'change_order_page.dart';
import '../estimates/data/estimates_repository.dart' show Json;
import 'change_orders_repository.dart';

export 'change_orders_repository.dart';

/// Trạng thái phát sinh: nhãn + màu chip (app cũ: ChangeOrderStatus.color).
const coStatus = <String, (String, Color)>{
  'draft': ('Nháp', Color(0xFF9CA3AF)),
  'sent': ('Chờ khách duyệt', Color(0xFF3B82F6)),
  'approved': ('Đã duyệt', Color(0xFF22C55E)),
  'rejected': ('Khách từ chối', Color(0xFFEF4444)),
  'cancelled': ('Đã huỷ', Color(0xFF6B7280)),
};

/// F3: tab Phát sinh (app cũ: ChangeOrderTab). Thẻ từng phát sinh (lý do, số dòng, chênh lệch do estimator tính)
/// + nút theo vai: thợ gửi / huỷ, khách duyệt / từ chối. "Phát sinh mới" mở trang lập (app cũ: ChangeOrderPage).
class ChangeOrdersTab extends StatefulWidget {
  const ChangeOrdersTab({
    super.key,
    required this.projectId,
    required this.isContractor,
    this.canCreate = false,
    this.onChanged,
    this.signedQuoteId,
    this.repo,
  });
  final String projectId;
  final bool isContractor;
  final bool canCreate;
  final VoidCallback? onChanged;

  /// Báo giá đã ký (lấy dòng có sẵn khi lập phát sinh, như "chọn từ estimate" của app cũ).
  final String? signedQuoteId;
  final ChangeOrdersRepository? repo;

  @override
  State<ChangeOrdersTab> createState() => ChangeOrdersTabState();
}

class ChangeOrdersTabState extends State<ChangeOrdersTab> {
  late final _repo = widget.repo ?? getIt<ChangeOrdersRepository>();
  late final _loader = AsyncLoader<List<Json>>(
    () => _repo.list(widget.projectId),
    cacheKey: 'change-orders:${widget.projectId}',
    cache: getIt.isRegistered<SwrCache>() ? getIt<SwrCache>() : null,
    tasks: getIt.isRegistered<BackgroundTasks>() ? getIt<BackgroundTasks>() : null,
    label: 'Tải phát sinh',
  );

  @override
  void initState() {
    super.initState();
    _loader.load();
  }

  @override
  void dispose() {
    _loader.dispose();
    super.dispose();
  }

  Future<void> _act(Json c, String action, String ok) async {
    final r = await _repo.act(c['id'] as String, action);
    if (!mounted) return;
    context.toast(r.when(ok: (_) => ok, err: (e) => e.message));
    if (action == 'approve') widget.onChanged?.call();
    await _loader.load();
  }

  Future<void> _confirm(Json c, String action, String title, String content, String ok, {bool danger = false}) async {
    var yes = false;
    await showDialog<void>(
      context: context,
      builder: (_) => AppCupertinoAlertDialog(
        title: title,
        content: content,
        titleColor: danger ? Colors.red : null,
        submitButtonTitle: title.replaceAll('?', ''),
        onSubmit: () => yes = true,
      ),
    );
    if (yes) await _act(c, action, ok);
  }

  /// Mở trang lập phát sinh; lưu nháp xong tải lại.
  Future<void> openCreate() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ChangeOrderPage(projectId: widget.projectId, signedQuoteId: widget.signedQuoteId),
      ),
    );
    if (saved == true) await _loader.load();
  }

  @override
  Widget build(BuildContext context) => AsyncView<List<Json>>(
    loader: _loader,
    skeleton: const SkeletonList.cards(count: 2, lines: 3),
    builder: (_, items) => ListView(
      padding: tabListPadding(),
      children: [
        if (widget.canCreate)
          Padding(
            padding: EdgeInsets.only(bottom: 12.h),
            child: Align(
              alignment: Alignment.centerLeft,
              child: AppButton(
                key: const Key('new-change-order'),
                width: 170,
                height: 35,
                spacing: 8,
                prefixIcon: Icon(Icons.add, size: 22.sp, color: ColorName.primary),
                buttonType: ButtonType.outline,
                title: 'Phát sinh mới',
                onPressed: openCreate,
              ),
            ),
          ),
        if (items.isEmpty)
          const TabPlaceholder(
            icon: Icons.add_road_outlined,
            title: 'Chưa có phát sinh',
            message:
                'Phát sinh lập sau khi ký hợp đồng: thêm / bớt hạng mục, khách duyệt mới cộng vào giá trị hợp đồng.',
          ),
        for (final c in items) ...[_card(c), SizedBox(height: 12.h)],
      ],
    ),
  );

  Widget _card(Json c) {
    final st = c['status'] as String;
    final s = coStatus[st] ?? (st, ColorName.gray77);
    final d = (c['deltaVnd'] as num?) ?? 0;
    final lines = (c['lines'] as List? ?? const []).cast<Json>();
    final buttons = <Widget>[
      if (widget.isContractor && st == 'draft')
        AppButton(
          key: Key('co-send-${c['id']}'),
          title: 'Gửi khách',
          height: 40,
          onPressed: () => _act(c, 'send', 'Đã gửi khách'),
        ),
      if (widget.isContractor && const ['draft', 'sent'].contains(st))
        AppButton(
          key: Key('co-cancel-${c['id']}'),
          title: 'Huỷ phát sinh',
          height: 40,
          buttonType: ButtonType.outline,
          style: const AppButtonStyle(borderColor: Colors.red, textColor: Colors.red),
          onPressed: () =>
              _confirm(c, 'cancel', 'Huỷ phát sinh?', 'Phát sinh #${c['seq']} sẽ bị huỷ.', 'Đã huỷ', danger: true),
        ),
      if (!widget.isContractor && st == 'sent') ...[
        AppButton(
          key: Key('co-approve-${c['id']}'),
          title: 'Duyệt phát sinh',
          height: 40,
          onPressed: () => _confirm(
            c,
            'approve',
            'Duyệt phát sinh?',
            'Giá trị hợp đồng ${d >= 0 ? 'tăng' : 'giảm'} VND ${d.abs().toDouble().formattedPrice}.',
            'Đã duyệt',
          ),
        ),
        AppButton(
          key: Key('co-reject-${c['id']}'),
          title: 'Từ chối',
          height: 40,
          buttonType: ButtonType.outline,
          onPressed: () =>
              _confirm(c, 'reject', 'Từ chối phát sinh?', 'Thợ sẽ thấy phát sinh bị từ chối.', 'Đã từ chối'),
        ),
      ],
    ];
    return SectionCard(
      key: Key('co-${c['id']}'),
      title: 'Phát sinh #${c['seq']}',
      trailing: StatusPill(label: s.$1, color: s.$2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DetailRow(icon: Icons.notes_rounded, label: '${c['reason']}', maxLines: 3),
          SizedBox(height: 12.h),
          DetailRow(icon: Icons.list_alt_outlined, label: '${lines.length} dòng'),
          SizedBox(height: 8.h),
          for (final l in lines)
            Container(
              margin: EdgeInsets.only(bottom: 2.h, left: 38.w),
              padding: EdgeInsets.symmetric(vertical: 6.h, horizontal: 10.w),
              color: ColorName.whiteEE,
              child: AppText(
                '${l['changeType'] == 'add' ? '+ Thêm' : '− Bớt'} ${l['room'] ?? 'Chung'} · '
                '${surfaceLabel[l['surface']] ?? l['surface']} · ${l['label'] ?? l['work']}: ${l['quantity']} ${l['unit'] ?? 'm²'}',
                fontSize: 13,
                textAlign: TextAlign.left,
                maxLines: 2,
              ),
            ),
          SizedBox(height: 12.h),
          DetailRow(
            icon: Icons.payments_outlined,
            label: '${d >= 0 ? '+' : '−'} VND ${d.abs().toDouble().formattedPrice}',
            color: d >= 0 ? Colors.red.shade700 : Colors.green.shade700,
          ),
          if (c['clientNote'] != null) ...[
            SizedBox(height: 12.h),
            DetailRow(icon: Icons.chat_bubble_outline_rounded, label: 'Khách ghi: ${c['clientNote']}'),
          ],
          if (AttachedPhoto.listFrom(c['photos']).isNotEmpty) ...[
            SizedBox(height: 12.h),
            PhotoThumbs(photos: AttachedPhoto.listFrom(c['photos'])),
          ],
          if (c['deduction'] case final Json dd) ...[
            SizedBox(height: 12.h),
            AppText(
              'Đã trừ VND ${(dd['appliedVnd'] as num).toDouble().formattedPrice} vào '
              '${[for (final m in (dd['milestones'] as List).cast<Json>()) 'đợt ${m['seq']}'].join(', ')}',
              fontSize: 13,
              textColor: ColorName.gray55,
              textAlign: TextAlign.left,
              maxLines: 2,
            ),
            if ((dd['refundVnd'] as num) > 0)
              AppText(
                'Thợ hoàn cho khách VND ${(dd['refundVnd'] as num).toDouble().formattedPrice} (các đợt chưa trả không đủ để trừ)',
                fontSize: 13,
                textColor: Colors.orange.shade800,
                textAlign: TextAlign.left,
                maxLines: 2,
              ),
          ],
          if (buttons.isNotEmpty) ...[
            SizedBox(height: 16.h),
            for (final (i, b) in buttons.indexed) ...[if (i > 0) SizedBox(height: 8.h), b],
          ],
        ],
      ),
    );
  }
}
