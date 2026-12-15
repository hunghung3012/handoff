import 'package:flutter/material.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/result/result.dart';
import '../../estimates/presentation/estimates_tab.dart' show surfaceLabel;
import '../data/quotes_repository.dart';

const quoteStatusLabel = {
  'draft': 'Nháp',
  'sent': 'Đã gửi khách',
  'approved': 'Đã duyệt (khoá)',
  'rejected': 'Khách từ chối',
  'revision_requested': 'Khách yêu cầu sửa',
  'expired': 'Hết hạn',
  'superseded': 'Đã thay thế',
};

const tierLabel = {'min': 'thấp', 'median': 'trung bình', 'max': 'cao'};

/// E1/E3 (thợ: sửa nháp, gửi, version mới) + E5 (khách: duyệt / yêu cầu sửa / từ chối).
class QuotesTab extends StatefulWidget {
  const QuotesTab({super.key, required this.projectId, required this.isContractor, this.onChanged});
  final String projectId;
  final bool isContractor;

  /// Báo giá đổi trạng thái (vd. duyệt → dự án contracted): màn cha tải lại tab khác.
  final VoidCallback? onChanged;

  @override
  State<QuotesTab> createState() => QuotesTabState();
}

class QuotesTabState extends State<QuotesTab> {
  final _repo = getIt<QuotesRepository>();
  late final _loader = AsyncLoader<List<Json>>(
    () => _repo.list(widget.projectId),
    cacheKey: 'quotes:${widget.projectId}',
    cache: getIt<SwrCache>(),
    tasks: getIt<BackgroundTasks>(),
    label: 'Tải báo giá',
  );

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void dispose() {
    _loader.dispose();
    super.dispose();
  }

  Future<void> reload() => _loader.load();

  Future<void> _do(Future<Result<Json>> call, String ok) async {
    final r = await call;
    if (!mounted) return;
    r.when(
      ok: (_) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok)));
        widget.onChanged?.call();
      },
      err: (e) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message))),
    );
    await reload();
  }

  Future<String?> _note(String title) async {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: c, maxLines: 3, decoration: const InputDecoration(labelText: 'Ghi chú cho thợ (tuỳ chọn)')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Gửi')),
        ],
      ),
    );
  }

  Future<void> _respond(Json q, String action, String title, String ok) async {
    final note = await _note(title);
    if (note == null) return;
    await _do(_repo.respond(q['id'] as String, action, note: note.isEmpty ? null : note), ok);
  }

  Future<void> _editTerms(Json q) async {
    final t = q['terms'] as Json;
    var tier = q['priceTier'] as String;
    final warranty = TextEditingController(text: '${t['warrantyMonths']}');
    final valid = TextEditingController(text: '${t['validDays']}');
    final excl = TextEditingController(text: t['exclusions'] as String);
    final notes = TextEditingController(text: t['notes'] as String);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text('Sửa báo giá v${q['version']}'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                initialValue: tier,
                decoration: const InputDecoration(labelText: 'Mức giá đưa khách'),
                items: [
                  for (final k in const ['min', 'median', 'max'])
                    DropdownMenuItem(value: k, child: Text('${tierLabel[k]}: ${vnd((q['totals']['total'] as Json)[k] as num)}')),
                ],
                onChanged: (v) => set(() => tier = v ?? tier),
              ),
              TextField(controller: warranty, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Bảo hành (tháng)')),
              TextField(controller: valid, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Hiệu lực (ngày)')),
              TextField(controller: excl, maxLines: 2, decoration: const InputDecoration(labelText: 'Không bao gồm')),
              TextField(controller: notes, maxLines: 2, decoration: const InputDecoration(labelText: 'Ghi chú')),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Lưu')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await _do(
      _repo.update(q['id'] as String, priceTier: tier, terms: {
        'warrantyMonths': int.tryParse(warranty.text) ?? t['warrantyMonths'],
        'validDays': int.tryParse(valid.text) ?? t['validDays'],
        'exclusions': excl.text,
        'notes': notes.text,
      }),
      'Đã lưu nháp',
    );
  }

  @override
  Widget build(BuildContext context) => AsyncView(
        loader: _loader,
        skeleton: const SkeletonList.cards(count: 2, lines: 6),
        isEmpty: (q) => q.isEmpty,
        empty: EmptyState(
          icon: Icons.description_outlined,
          message: widget.isContractor
              ? 'Chưa có báo giá. Vào tab Dự toán, mở 1 dự toán → "Lập báo giá".'
              : 'Thợ chưa gửi báo giá.',
        ),
        builder: (_, quotes) => ListView(padding: const EdgeInsets.all(12), children: [
          for (final q in quotes) _card(q),
        ]),
      );

  Widget _card(Json q) {
    final st = q['status'] as String;
    final t = q['terms'] as Json;
    final totals = q['totals'] as Json;
    final tier = q['priceTier'] as String;
    final id = q['id'] as String;
    return Card(
      child: ExpansionTile(
        initiallyExpanded: q == _loader.data?.first,
        title: Text('Báo giá v${q['version']} · ${vnd(q['amountVnd'] as num)}'),
        subtitle: Text('${quoteStatusLabel[st] ?? st}'
            '${q['validUntil'] != null && st == 'sent' ? ' · hạn ${(q['validUntil'] as String).substring(0, 10)}' : ''}'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedAlignment: Alignment.centerLeft,
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final l in q['lines'] as List) ...[
            Text('• ${l['room']} · ${surfaceLabel[l['surface']]}: ${l['label'] ?? l['normName']} — ${l['quantity']} ${l['unit']}'),
            // C1: sản phẩm đã chọn + nguồn giá (khách xem được; không có đơn giá nhập của thợ).
            for (final m in (l['materials'] as List? ?? const []))
              Padding(
                padding: const EdgeInsets.only(left: 16),
                child: Text(
                  '↳ Vật liệu: ${m['name']}${[m['brand'], m['sizeLabel'] ?? m['spec']].whereType<String>().map((x) => ' · $x').join()}'
                  ' (nguồn giá: ${m['source']}${m['verified'] == false && m['custom'] != true ? ', chưa kiểm chứng' : ''})',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
          const SizedBox(height: 8),
          Text('Trước thuế: ${vnd((totals['preTax'] as Json)[tier] as num)} · VAT: ${vnd((totals['vat'] as Json)[tier] as num)}'),
          Text('Tổng (mức ${tierLabel[tier]}): ${vnd(q['amountVnd'] as num)}', style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text('Thanh toán theo đợt:'),
          for (final p in t['paymentPlan'] as List) Text('  – ${p['name']}: ${p['percent']}%'),
          Text('Bảo hành ${t['warrantyMonths']} tháng · hiệu lực ${t['validDays']} ngày kể từ khi gửi'),
          if ((t['exclusions'] as String).isNotEmpty) Text('Không bao gồm: ${t['exclusions']}'),
          if ((t['notes'] as String).isNotEmpty) Text('Ghi chú: ${t['notes']}'),
          if (q['clientNote'] != null) Text('Khách ghi: ${q['clientNote']}', style: const TextStyle(fontStyle: FontStyle.italic)),
          if (q['snapshotHash'] != null)
            Text('Đã khoá · mã ${(q['snapshotHash'] as String).substring(0, 12)}', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 4, children: [
            OutlinedButton.icon(
              onPressed: () => downloadPdf(context, '/v1/quotes/$id/pdf', 'bao-gia-v${q['version']}.pdf'),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('PDF'),
            ),
            if (widget.isContractor && st == 'draft') ...[
              OutlinedButton(onPressed: () => _editTerms(q), child: const Text('Sửa')),
              FilledButton(onPressed: () => _do(_repo.send(id), 'Đã gửi khách'), child: const Text('Gửi khách')),
            ],
            if (widget.isContractor && const ['revision_requested', 'rejected', 'expired'].contains(st))
              FilledButton(onPressed: () => _do(_repo.revise(id), 'Đã tạo version mới (nháp)'), child: const Text('Lập version mới')),
            if (!widget.isContractor && st == 'sent') ...[
              FilledButton(
                  onPressed: () => _respond(q, 'approve', 'Duyệt báo giá v${q['version']}?', 'Đã duyệt'),
                  child: const Text('Duyệt')),
              OutlinedButton(
                  onPressed: () => _respond(q, 'request-revision', 'Yêu cầu sửa', 'Đã gửi yêu cầu sửa'),
                  child: const Text('Yêu cầu sửa')),
              TextButton(onPressed: () => _respond(q, 'reject', 'Từ chối báo giá', 'Đã từ chối'), child: const Text('Từ chối')),
            ],
          ]),
        ],
      ),
    );
  }
}
