import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../common/common.dart';
import '../../common/widgets/on_behalf_dialog.dart';
import '../../core/di/injector.dart';
import '../../core/network/api_exception.dart';
import '../../core/photos/project_photos_repository.dart';
import '../../core/result/result.dart';
import '../estimates/data/estimates_repository.dart' show Json;
import '../estimates/presentation/work_labels.dart';
import 'cash_payment_dialog.dart';
import 'change_order_page.dart';
import 'change_order_payment_card.dart';
import 'change_order_qr.dart';
import 'change_orders_repository.dart';
import 'manual_change_order_page.dart';

export 'change_orders_repository.dart';

/// Trạng thái phát sinh: nhãn + màu chip (app cũ: ChangeOrderStatus.color).
const coStatus = <String, (String, Color)>{
  'draft': ('Nháp', Color(0xFF9CA3AF)),
  'sent': ('Chờ khách duyệt', Color(0xFF3B82F6)),
  'approved': ('Đã duyệt', Color(0xFF22C55E)),
  'rejected': ('Khách từ chối', Color(0xFFEF4444)),
  'cancelled': ('Đã huỷ', Color(0xFF6B7280)),
};

enum _Kind { manual, items }

/// F3, G4 [5]: lập phát sinh theo hạng mục để khách duyệt hoặc nhập số tiền để thợ Xuất.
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
  String? _exporting;
  late final _repo = widget.repo ?? getIt<ChangeOrdersRepository>();
  late final _loader = AsyncLoader<List<Json>>(
    () => _repo.list(widget.projectId),
    cacheKey: 'change-orders:${widget.projectId}',
    cache: getIt.isRegistered<SwrCache>() ? getIt<SwrCache>() : null,
    tasks: getIt.isRegistered<BackgroundTasks>() ? getIt<BackgroundTasks>() : null,
    label: 'Tải phát sinh',
  );

  TabController? _tabs;
  int _tabIndex = -1;
  bool _active = false;
  StreamSubscription<Json>? _events;
  Timer? _refresh;
  Timer? _reconnect;

  /// G4 [6]: vị trí tab Phát sinh thay đổi theo vai trò và trạng thái dự án.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tabs?.removeListener(_syncTab);
    _tabs = DefaultTabController.maybeOf(context);
    final view = context.findAncestorWidgetOfExactType<TabBarView>();
    _tabIndex = view?.children.indexOf(widget) ?? -1;
    _tabs?.addListener(_syncTab);
    _syncTab();
  }

  /// G4 [6]: ngừng nghe ngay khi rời tab, kể cả khi TabBarView còn giữ widget.
  void _syncTab() {
    final active = _tabs == null || _tabIndex < 0 || _tabs!.index == _tabIndex;
    if (_active == active) return;
    _active = active;
    if (active) {
      _listenForPayments();
    } else {
      _stopListening();
    }
  }

  /// G4 [6]: tải bù khi kết nối lại, gom các sự kiện giao dịch và yêu cầu cùng đợt.
  void _listenForPayments() {
    _events = _repo.paymentEvents(widget.projectId).listen(
      (_) {
        _refresh?.cancel();
        _refresh = Timer(const Duration(milliseconds: 250), _loader.load);
      },
      onError: (Object error) {
        if (error is ApiException && error.code == 'UNAUTHORIZED') return;
        debugPrint('Mất kết nối thanh toán (${error.runtimeType}), thử lại sau 3 giây.');
        _retryPayments();
      },
      onDone: _retryPayments,
      cancelOnError: true,
    );
    _loader.load();
  }

  /// G4 [6]: kết nối lại khi gateway đóng luồng hoặc mất mạng.
  void _retryPayments() {
    _reconnect?.cancel();
    _reconnect = Timer(const Duration(seconds: 3), _listenForPayments);
  }

  /// G4 [6]: huỷ cả kết nối đang chờ và các lần tải đã hẹn.
  void _stopListening() {
    _refresh?.cancel();
    _reconnect?.cancel();
    _events?.cancel();
    _events = null;
  }

  @override
  void dispose() {
    _tabs?.removeListener(_syncTab);
    _stopListening();
    _loader.dispose();
    super.dispose();
  }

  Future<void> _act(Json c, String action, String ok, {Json? onBehalf}) async {
    final r = await _repo.act(c['id'] as String, action, onBehalf: onBehalf);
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

  /// G4 [5]: chọn cách lập ở cả nút trong tab và menu của dự án.
  Future<void> openCreate() async {
    if (!widget.isContractor || !widget.canCreate) return;
    final kind = await AppBottomSheet.show<_Kind>(
      context,
      builder: (ctx) => AppBottomSheet(
        title: 'Phát sinh mới',
        child: SingleChildScrollView(
          child: Column(
            children: [
              ListTile(
                key: const Key('co-new-manual'),
                leading: const Icon(Icons.qr_code_rounded, color: ColorName.primary),
                title: const AppText('Nhập số tiền', textAlign: TextAlign.left, fontWeight: FontWeight.w600),
                subtitle: const Text('Lưu nháp rồi xuất mã QR cho khách chuyển khoản.'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(ctx, _Kind.manual),
              ),
              const Divider(height: 1, color: ColorName.grayF0),
              ListTile(
                key: const Key('co-new-items'),
                leading: const Icon(Icons.list_alt_rounded, color: ColorName.primary),
                title: const AppText('Theo hạng mục', textAlign: TextAlign.left, fontWeight: FontWeight.w600),
                subtitle: const Text('Thêm hoặc bớt hạng mục rồi gửi khách duyệt.'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(ctx, _Kind.items),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || kind == null) return;
    if (kind == _Kind.manual) return _openManual();
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ChangeOrderPage(projectId: widget.projectId, signedQuoteId: widget.signedQuoteId),
      ),
    );
    if (mounted && saved == true) await _loader.load();
  }

  /// G4 [5]: dùng chung form cho nháp mới và nháp đã lưu.
  Future<void> _openManual([Json? draft]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ManualChangeOrderPage(projectId: widget.projectId, repo: _repo, draft: draft),
      ),
    );
    if (mounted && saved == true) await _loader.load();
  }

  /// G4 [5]: chỉ xuất sau khi thợ xác nhận khoản cộng vào hợp đồng.
  Future<void> _export(Json draft) async {
    if (_exporting != null) return;
    final id = draft['id'] as String;
    final amount = draft['deltaVnd'] as int;
    var confirmed = false;
    await showDialog<void>(
      context: context,
      builder: (_) => AppCupertinoAlertDialog(
        title: 'Xuất phát sinh?',
        content: 'Khoản ${vnd(amount)} sẽ cộng vào giá trị hợp đồng và hiện mã QR cho khách. Không cần khách duyệt.',
        submitButtonTitle: 'Xuất & tạo QR',
        onSubmit: () => confirmed = true,
      ),
    );
    if (!mounted || !confirmed || _exporting != null) return;
    setState(() => _exporting = id);
    final result = await _repo.export(id);
    if (!mounted) return;
    setState(() => _exporting = null);
    switch (result) {
      case Err(:final error):
        context.toast(error.message);
      case Ok(:final value):
        widget.onChanged?.call();
        _loader.load();
        await showChangeOrderQr(
          context,
          _repo,
          value['transferRequestId'] as String,
          value['deltaVnd'] as int? ?? amount,
          _loader,
        );
    }
  }

  /// G4 [7]: tải lại cả số còn thiếu và lịch sử sau khi ghi tiền mặt, kể cả khi mất SSE.
  Future<void> _recordCash(Json payment) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CashPaymentDialog(
        projectId: widget.projectId,
        requestId: payment['requestId'] as String,
        remainingVnd: payment['remainingVnd'] as int,
        repo: _repo,
      ),
    );
    if (!mounted || saved != true) return;
    widget.onChanged?.call();
    await _loader.load();
  }

  @override
  Widget build(BuildContext context) => AsyncView<List<Json>>(
    loader: _loader,
    skeleton: const SkeletonList.cards(count: 2, lines: 3),
    builder: (_, items) => ListView(
      padding: tabListPadding(),
      children: [
        if (widget.isContractor && widget.canCreate)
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
            message: 'Các khoản phát sinh sau khi ký hợp đồng sẽ hiện ở đây.',
          ),
        for (final c in items) ...[_card(c), SizedBox(height: 12.h)],
      ],
    ),
  );

  Widget _card(Json c) {
    if (c['kind'] == 'manual') return _manualCard(c);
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
      if (widget.isContractor && st == 'sent')
        OnBehalfButton(
          key: Key('co-on-behalf-${c['id']}'),
          projectId: widget.projectId,
          title: 'Khách đã duyệt',
          subject: 'Phát sinh #${c['seq']} · ${c['reason']}',
          onConfirm: (input) => _act(c, 'approve', 'Đã duyệt thay khách', onBehalf: input),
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
                '${l['changeType'] == 'add' ? '+ Thêm' : '− Bớt'} '
                '${workTitle(l['room'] ?? 'Việc chung', l['surface'], l['label'] ?? l['work'])}: '
                '${l['quantity']} ${unitLabel(l['unit'] ?? (l['surface'] == 'other' ? '' : 'm²'))}',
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
          if (c['onBehalf'] case final Json evidence) OnBehalfLabel(evidence),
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

  /// G4 [5][6]: thợ thao tác trên nháp, sau khi xuất hai bên dùng chung thẻ thanh toán.
  Widget _manualCard(Json c) {
    final id = c['id'] as String;
    final status = c['status'] as String;
    final title = c['title'] as String? ?? 'Phát sinh #${c['seq']}';
    final photos = AttachedPhoto.listFrom(c['photos']);
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppText(c['reason'] as String, textAlign: TextAlign.left, fontSize: 16),
        if (photos.isNotEmpty) ...[SizedBox(height: 12.h), PhotoThumbs(photos: photos)],
        SizedBox(height: 14.h),
        AppText(
          vnd(c['deltaVnd'] as int),
          fontSize: 20,
          fontWeight: FontWeight.w700,
          textAlign: TextAlign.left,
          maxLines: 1,
          enableAutoResize: true,
        ),
        if (widget.isContractor && status == 'draft') ...[
          SizedBox(height: 16.h),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  key: Key('co-edit-$id'),
                  title: 'Sửa',
                  height: 40,
                  buttonType: ButtonType.outline,
                  isButtonDisabled: _exporting == id,
                  onPressed: () => _openManual(c),
                ),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: AppButton(
                  key: Key('co-cancel-$id'),
                  title: 'Huỷ',
                  height: 40,
                  buttonType: ButtonType.outline,
                  style: const AppButtonStyle(borderColor: Colors.red, textColor: Colors.red),
                  isButtonDisabled: _exporting == id,
                  onPressed: () => _confirm(c, 'cancel', 'Huỷ phát sinh?', 'Phát sinh #${c['seq']} sẽ bị huỷ.', 'Đã huỷ', danger: true),
                ),
              ),
            ],
          ),
          SizedBox(height: 10.h),
          AppButton(
            key: Key('co-export-$id'),
            title: 'Xuất & tạo QR',
            prefixIcon: const Icon(Icons.qr_code_rounded, color: ColorName.white),
            spacing: 8,
            isLoading: _exporting == id,
            isButtonDisabled: _exporting != null,
            onPressed: () => _export(c),
          ),
        ],
      ],
    );
    if (c['payment'] case final Json payment) {
      return ChangeOrderPaymentCard(
        key: Key('co-$id'),
        title: title,
        details: details,
        payment: payment,
        repo: _repo,
        onRecordCash: widget.isContractor ? () => _recordCash(payment) : null,
      );
    }
    final (label, color) = status == 'approved'
        ? ('Chờ thanh toán', ColorName.primary)
        : coStatus[status] ?? (status, ColorName.gray77);
    return SectionCard(
      key: Key('co-$id'),
      title: title,
      trailing: StatusPill(label: label, color: color),
      child: details,
    );
  }
}
