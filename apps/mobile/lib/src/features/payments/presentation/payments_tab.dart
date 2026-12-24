import 'package:flutter/material.dart';

import '../../../common/common.dart';
import '../../../common/widgets/on_behalf_dialog.dart';
import '../../../core/di/injector.dart';
import '../../../core/photos/project_photos_repository.dart';
import '../../../core/result/result.dart';
import '../data/payments_repository.dart';

const milestoneStatusLabel = {
  'upcoming': 'Chưa tới mốc',
  'due': 'Đến hạn',
  'overdue': 'Quá hạn',
  'client_paid': 'Khách báo đã trả',
  'confirmed': 'Thợ đã nhận',
  'waived': 'Miễn (đã trừ hết do phát sinh giảm)',
};

String _date(Object? iso) => iso == null ? '' : (iso as String).substring(0, 10);

Future<void> _run(BuildContext context, Future<Result<Json>> call, String ok, VoidCallback after) async {
  final r = await call;
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.when(ok: (_) => ok, err: (e) => e.message))));
  after();
}

/// G1–G3: lịch đợt thanh toán. Khách báo đã trả, thợ xác nhận.
class PaymentsTab extends StatefulWidget {
  const PaymentsTab({super.key, required this.projectId, required this.isContractor, this.onChanged});
  final String projectId;
  final bool isContractor;
  final VoidCallback? onChanged;
  @override
  State<PaymentsTab> createState() => _PaymentsTabState();
}

class _PaymentsTabState extends State<PaymentsTab> {
  final _repo = getIt<PaymentsRepository>();
  late final _loader = AsyncLoader<List<Json>>(
    () => _repo.milestones(widget.projectId),
    cacheKey: 'milestones:${widget.projectId}',
    cache: getIt<SwrCache>(),
    tasks: getIt<BackgroundTasks>(),
    label: 'Tải đợt thanh toán',
  );

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _loader.dispose();
    super.dispose();
  }

  Future<void> _load() => _loader.load();

  Future<void> _pay(Json m) async {
    final v = await showDialog<(List<String>, List<String>)>(
      context: context,
      builder: (_) => TextPhotoDialog(
        title: 'Báo đã trả: ${m['name']}',
        labels: const ['Ghi chú (ngân hàng, mã giao dịch…)'],
        photoLabel: 'Ảnh chuyển khoản',
        projectId: widget.projectId,
        kind: 'payment',
        okLabel: 'Đã chuyển',
      ),
    );
    if (v == null || !mounted) return;
    final note = v.$1[0];
    await _run(context, _repo.pay(m['id'] as String, note: note.isEmpty ? null : note, proofPhotoIds: v.$2), 'Đã báo thợ', _load);
  }

  @override
  Widget build(BuildContext context) => AsyncView(
        loader: _loader,
        skeleton: const SkeletonList.tiles(count: 4),
        isEmpty: (items) => items.isEmpty,
        empty: const EmptyState(icon: Icons.payments_outlined, message: 'Lịch thanh toán có sau khi khách duyệt báo giá.'),
        builder: (_, items) => ListView(padding: const EdgeInsets.all(12), children: [
          for (final m in items)
            Card(
              child: ListTile(
                leading: CircleAvatar(child: Text('${m['seq']}')),
                title: Text('${m['name']}${m['percent'] != null ? ' (${m['percent']}%)' : ''} · ${vnd(m['amountVnd'] as num)}'),
                subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text([
                    milestoneStatusLabel[m['status']] ?? '${m['status']}',
                    if (m['dueAt'] != null && const ['due', 'overdue'].contains(m['status'])) 'hạn ${_date(m['dueAt'])}',
                    if (m['paidNote'] != null) 'ghi chú: ${m['paidNote']}',
                    if (m['retention'] == true) 'giữ lại bảo hành, trả khi đóng dự án',
                    // F3: phát sinh giảm đã trừ vào đợt này (số gốc + từng lần trừ, do estimator tính).
                    if (m['originalAmountVnd'] != null)
                      'gốc ${vnd(m['originalAmountVnd'] as num)}, ${[
                        for (final a in (m['adjustments'] as List? ?? const []).cast<Map<String, dynamic>>())
                          'trừ phát sinh #${a['changeOrderSeq']} ${vnd((a['amountVnd'] as num).abs())}',
                      ].join(', ')}',
                  ].join(' · ')),
                  PhotoThumbs(photos: AttachedPhoto.listFrom(m['proofPhotos'])),
                  if (m['onBehalf'] case final Json evidence) OnBehalfLabel(evidence),
                  // F1 [4]: phát sinh G4 đã theo dõi tiền riêng ở thẻ thanh toán.
                  if (widget.isContractor && m['hasTransferRequest'] == true &&
                      const ['due', 'overdue'].contains(m['status']))
                    const AppText(
                      'Vào tab Phát sinh để ghi tiền ở thẻ thanh toán phát sinh.',
                      textColor: ColorName.gray55, textAlign: TextAlign.left,
                    )
                  else if (widget.isContractor && const ['due', 'overdue'].contains(m['status']))
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: OnBehalfButton(
                        key: Key('pay-on-behalf-${m['id']}'),
                        projectId: widget.projectId,
                        title: 'Đã nhận tiền',
                        subject: '${m['name']} · ${vnd(m['amountVnd'] as num)}',
                        payment: true,
                        onConfirm: (input) => _run(
                          context, _repo.pay(m['id'] as String, onBehalf: input), 'Đã ghi nhận tiền', _load,
                        ),
                      ),
                    ),
                ]),
                trailing: switch ((widget.isContractor, m['status'])) {
                  (false, 'due' || 'overdue') => FilledButton(onPressed: () => _pay(m), child: const Text('Đã trả')),
                  (true, 'client_paid') => FilledButton(
                      onPressed: () => _run(context, _repo.confirm(m['id'] as String), 'Đã xác nhận', _load),
                      child: const Text('Đã nhận')),
                  (_, 'confirmed') => const Icon(Icons.check_circle, color: Colors.green),
                  (_, 'waived') => const Icon(Icons.remove_circle_outline),
                  (_, 'overdue') => const Icon(Icons.warning_amber, color: Colors.red),
                  _ => null,
                },
              ),
            ),
        ]),
      );
}
