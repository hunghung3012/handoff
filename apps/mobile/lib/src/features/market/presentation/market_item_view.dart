import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../common/common.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../catalog/presentation/material_form_dialog.dart';
import '../../estimates/presentation/work_labels.dart' show unitLabel;
import '../domain/market.dart';

String shortDate(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

const unclearNote = 'Chưa rõ giá theo tấm hay m²';

/// "≈ 107.500 đ/m²"; tên món đã ghi giá theo m² thì không có dấu ≈.
String? perM2Text(MarketItem m) =>
    m.pricePerM2 == null ? null : '${m.perM2IsExact ? '' : '≈ '}${vnd(m.pricePerM2)}/m²';

class MarketImage extends StatelessWidget {
  const MarketImage(this.url, {super.key, this.fit = BoxFit.cover});
  final String? url;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final empty = ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(child: Icon(Icons.image_outlined, color: scheme.outline)),
    );
    if (url == null) return empty;
    return Image.network(
      url!,
      fit: fit,
      // Web: ảnh của Google có thể không cho đọc điểm ảnh, khi đó vẽ bằng thẻ <img>.
      webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
      errorBuilder: (_, _, _) => empty,
    );
  }
}

/// Mở form "Thêm vật liệu" điền sẵn. Thợ kiểm lại đơn vị và giá rồi mới lưu; đây là đường duy nhất giá Thị trường rời khỏi mục này.
Future<bool> saveMarketItem(BuildContext context, CatalogRepository catalog, MarketItem m, DateTime searchedAt) async {
  final cats = (await catalog.categories()).when(
    ok: (v) => v,
    err: (e) {
      if (context.mounted) context.toast(e.message);
      return null;
    },
  );
  if (cats == null || cats.isEmpty || !context.mounted) return false;
  String cut(String s, int n) => s.length <= n ? s : s.substring(0, n);
  final shop = '${vnd(m.priceVnd)}${m.soldBy == null ? '' : '/${unitLabel(m.soldBy)}'}';
  final saved = await showDialog<bool>(
    context: context,
    builder: (_) => MaterialFormDialog(
      repo: catalog,
      categories: cats,
      initialCategoryId: cats.any((c) => c.id == m.category) ? m.category : 'khac',
      initialName: cut(m.title, 200),
      initialSpec: m.spec,
      initialUnit: m.soldBy,
      initialSupplier: cut(m.seller, 120),
      initialQuotedAt: '${searchedAt.year}-${shortDate(searchedAt).split('/').reversed.join('-')}',
      initialNote: 'Giá tham khảo từ Thị trường ngày ${shortDate(searchedAt)}/${searchedAt.year}, shop ghi $shop',
      pricesByUnit: m.unitPrices,
      priceHint: m.unitClear
          ? 'Shop ghi $shop. Kiểm lại đơn vị, VAT và phí giao trước khi lưu.'
          : 'Shop ghi ${vnd(m.priceVnd)}, chưa rõ theo đơn vị nào. Hỏi shop rồi nhập giá.',
      via: 'market',
    ),
  );
  return saved ?? false;
}

/// Màn 3: chi tiết món.
class MarketDetailScreen extends StatelessWidget {
  const MarketDetailScreen({super.key, required this.item, required this.searchedAt, required this.onSave});
  final MarketItem item;
  final DateTime searchedAt;
  final Future<void> Function(BuildContext context) onSave;

  /// Nguồn giá không trả link trang bán nên mở trang tìm Google.
  static Uri googleUri(MarketItem m) => Uri.https('www.google.com', '/search', {'q': '${m.title} ${m.seller}'.trim()});

  @override
  Widget build(BuildContext context) {
    final m = item;
    final theme = Theme.of(context);
    Widget fact(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 120, child: Text(label, style: TextStyle(color: theme.colorScheme.outline))),
        Expanded(child: Text(value)),
      ]),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Chi tiết món')),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(height: 260, child: MarketImage(m.imageUrl, fit: BoxFit.contain)),
            ),
            const SizedBox(height: 16),
            Text(m.title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(vnd(m.priceVnd),
                style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, color: theme.colorScheme.primary)),
            if (perM2Text(m) case final t?) Text(t),
            if (!m.unitClear) Text('⚠ $unclearNote', style: TextStyle(color: Colors.amber.shade900)),
            const Divider(height: 28),
            fact('Quy cách', m.spec ?? 'Tên món không ghi'),
            if (m.soldBy != null) fact('Bán theo', unitLabel(m.soldBy)),
            fact('Nơi bán', m.seller.isEmpty ? 'Không rõ' : m.seller),
            fact('Nguồn', m.isMarketplace ? 'Sàn TMĐT' : 'Tiệm'),
            fact('Cập nhật', '${shortDate(searchedAt)}/${searchedAt.year}'),
            const SizedBox(height: 8),
            Text('Giá trên mạng chỉ để tham khảo, không tự vào dự toán.',
                style: TextStyle(fontSize: 12.5, color: theme.colorScheme.outline)),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key('market-detail-save'),
              onPressed: () => onSave(context),
              icon: const Icon(Icons.add),
              label: const Text('Lưu vào Của tôi'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('market-detail-google'),
              onPressed: () => launchUrl(googleUri(m), mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.open_in_new),
              label: const Text('Mở trên Google'),
            ),
          ]),
        ),
      ),
    );
  }
}
