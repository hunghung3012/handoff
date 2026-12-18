import 'package:flutter/material.dart';

import '../data/catalog_repository.dart';
import 'materials_tab.dart';

/// C6 [3]: gi? l?i v?o c? t?i khi chuy?n h??ng ? b??c [6].
class MaterialsManagerScreen extends StatelessWidget {
  const MaterialsManagerScreen({super.key, this.repo, this.initialTab = 0});
  final CatalogRepository? repo;
  final int initialTab;

  @override
  Widget build(BuildContext context) => MaterialsTab(repo: repo, initialTab: initialTab == 0 ? 1 : 0);
}
