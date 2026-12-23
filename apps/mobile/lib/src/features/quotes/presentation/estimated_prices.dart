part of 'quote_detail_screen.dart';

/// ApiException chỉ giữ mã lỗi. Khi send trả CONFLICT, đọc đúng snapshot
/// bất biến để lấy danh sách giá và mở lại cùng dự toán nếu thợ cần xem.
Future<Json?> _estimatedSnapshot(Result<Json> sent, Json quote) async {
  if (sent is! Err<Json> ||
      sent.error.status != 409 ||
      sent.error.code != 'CONFLICT' ||
      quote['estimateId'] == null) {
    return null;
  }
  final loaded = await getIt<EstimatesRepository>().get(quote['estimateId']);
  if (loaded is! Ok<Json>) return null;
  final estimate = loaded.value;
  if (estimate['result']?['estimatedResources'] case [_, ...]) return estimate;
  return null;
}

Future<bool> _reviewPrices(BuildContext context, Json estimate) async {
  final rows = (estimate['result']['estimatedResources'] as List).cast<Json>();
  final send = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: const Text('Còn giá ước tính'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                "${r['name']} · ${vnd(r['unitPrice'])}/${unitLabel(r['unit'])}\n${unitLabel((r['lines'] as List).join(', '))}",
              ),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Xem lại giá')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Vẫn gửi')),
      ],
    ),
  );
  if (!context.mounted || send == null) return false;
  if (send) return true;
  await Navigator.push<void>(context, MaterialPageRoute(builder: (_) => EstimateDetailScreen(estimate: estimate)));
  return false;
}
