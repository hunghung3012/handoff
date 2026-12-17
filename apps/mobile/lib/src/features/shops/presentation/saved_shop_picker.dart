import 'package:flutter/material.dart';

import '../../../core/result/result.dart';
import '../data/saved_shops_repository.dart';
import '../domain/shop.dart';

/// Chọn 1 đại lý đã lưu (vd. ô "Nhà cung cấp / đại lý" khi thêm vật liệu): đúng tên tiệm, không gõ lại / sai chính tả.
Future<SavedShop?> pickSavedShop(
  BuildContext context,
  SavedShopsRepository repo,
) => showDialog<SavedShop>(
  context: context,
  builder: (_) => _SavedShopPicker(repo),
);

class _SavedShopPicker extends StatefulWidget {
  const _SavedShopPicker(this.repo);
  final SavedShopsRepository repo;
  @override
  State<_SavedShopPicker> createState() => _SavedShopPickerState();
}

class _SavedShopPickerState extends State<_SavedShopPicker> {
  Result<List<SavedShop>>? _r;
  String _q = '';

  @override
  void initState() {
    super.initState();
    widget.repo.list().then((r) {
      if (mounted) setState(() => _r = r);
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Chọn đại lý đã lưu'),
    content: SizedBox(
      width: 420,
      height: 420,
      child: switch (_r) {
        null => const Center(child: CircularProgressIndicator()),
        Err(:final error) => Text(
          error.message,
          style: const TextStyle(color: Colors.red),
        ),
        Ok(value: final all) when all.isEmpty => const Text(
          'Chưa lưu đại lý nào. Vào tab Cửa hàng, bấm biểu tượng lưu trên thẻ cửa hàng.',
        ),
        Ok(value: final all) => Column(
          children: [
            TextField(
              key: const Key('saved-shop-filter'),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Lọc theo tên',
              ),
              onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
            ),
            Expanded(
              child: ListView(
                children: [
                  for (final s in all.where(
                    (s) => _q.isEmpty || s.shop.name.toLowerCase().contains(_q),
                  ))
                    ListTile(
                      key: Key('saved-shop-${s.id}'),
                      leading: const Icon(Icons.storefront),
                      title: Text(s.shop.name),
                      subtitle: Text(
                        [
                          if (s.note != null) s.note!,
                          if (s.shop.address.isNotEmpty) s.shop.address,
                        ].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => Navigator.pop(context, s),
                    ),
                ],
              ),
            ),
          ],
        ),
      },
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Đóng'),
      ),
    ],
  );
}
