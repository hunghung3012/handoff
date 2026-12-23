import 'package:flutter/material.dart';
import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/result/result.dart';
import '../../catalog/presentation/material_picker_screen.dart';
import '../data/estimates_repository.dart';
import 'work_labels.dart';

/// C2 [2.5]: hao phí, đơn giá và nguồn giá của 1 việc. Có [selection] thì chọn vật liệu / sửa giá được.
Future<void> showWorkDetail(
  BuildContext context,
  String projectId,
  String code, {
  EstimateSelection? selection,
  VoidCallback? onChanged,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) =>
      FractionallySizedBox(heightFactor: 0.85, child: _WorkDetailSheet(projectId, code, selection, onChanged)),
);

/// Nhãn nguồn giá cho thợ (khách không thấy).
class PriceBadge extends StatelessWidget {
  const PriceBadge(this.basis, {super.key, this.city});
  final String? basis, city;
  @override
  Widget build(BuildContext context) {
    final label = switch (basis) {
      'published' || 'catalog' => 'Sở XD',
      'borrowed' => 'Mượn giá ${city ?? ""}',
      'nearest' => 'Cỡ gần nhất',
      'computed' => 'Tính ra',
      'reference' => 'Tham khảo tỉnh khác',
      'estimated' => 'Ước tính',
      'provisional' => 'Giá tạm',
      'contractor' => 'Thợ nhập',
      _ => '',
    };
    if (label.isEmpty) return const SizedBox.shrink();
    final color = switch (basis) {
      'estimated' => Colors.orange.shade200,
      'published' || 'catalog' || 'contractor' => ColorName.grayF0,
      _ => Colors.amber.shade100,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
      child: Text(label, style: const TextStyle(fontSize: 12, color: Colors.black87)),
    );
  }
}

class _WorkDetailSheet extends StatefulWidget {
  const _WorkDetailSheet(this.projectId, this.code, this.selection, this.onChanged);
  final String projectId, code;
  final EstimateSelection? selection;
  final VoidCallback? onChanged;
  @override
  State<_WorkDetailSheet> createState() => _WorkDetailSheetState();
}

class _WorkDetailSheetState extends State<_WorkDetailSheet> {
  late Future<Result<Json>> _future = _load();
  Future<Result<Json>> _load() => getIt<EstimatesRepository>().workDetail(widget.projectId, widget.code);

  void _change(VoidCallback action) {
    setState(action);
    widget.onChanged?.call();
  }

  Future<void> _material(EstimateSelection s, Json r, String? region) async {
    final id = r['id'] as String;
    final picked = await pickMaterial(
      context,
      categoryId: r['categoryId'],
      region: region,
      title: r['name'], current: s.materials[id]);
    if (picked == null || !mounted) return;
    _change(() {
      s.materials[id] = picked;
      s.overrides.remove(id);
    });
  }

  Future<void> _price(EstimateSelection s, Json r) async {
    final id = r['id'] as String;
    final price = await showDialog<Json>(context: context, builder: (_) => _PriceDialog(r, s.overrides[id]));
    if (price == null || !mounted) return;
    _change(() {
      s.overrides[id] = price;
      s.materials.remove(id);
    });
  }

  Widget _resource(Json r, String? region) {
    final s = widget.selection;
    final id = r['id'] as String;
    final material = s?.materials[id];
    final price = s?.overrides[id];
    final edited = price != null || material != null;
    final basis = price != null || material?.custom == true
        ? 'contractor'
        : material != null
        ? 'catalog'
        : r['priceBasis'];
    final unit = unitLabel(r['unit']);
    final kind = const {'material': 'Vật tư', 'labor': 'Nhân công', 'machine': 'Máy'}[r['kind']];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text([?kind, r['name']].join(' · '), style: Theme.of(context).textTheme.titleSmall),
            if (material != null) Text(material.name),
            Text(
              "Định mức ${r['quantity']} $unit · ${vnd(material?.unitPrice ?? price?['median'] ?? r['unitPrice']['median'])}/$unit",
            ),
            PriceBadge(basis, city: r['borrowedFrom']),
            Text(price?['reason'] ?? material?.sourceLabel ?? r['priceSource'] ?? ''),
            if (!edited && r['priceNote'] != null) Text(r['priceNote']),
            if (s != null && kind != null)
              Wrap(
                children: [
                  if (r['kind'] == 'material' && r['categoryId'] != null)
                    TextButton(onPressed: () => _material(s, r, region), child: const Text('Chọn vật liệu')),
                  TextButton(onPressed: () => _price(s, r), child: const Text('Sửa giá')),
                  if (edited)
                    TextButton(
                      onPressed: () => _change(() {
                        s.overrides.remove(id);
                        s.materials.remove(id);
                      }),
                      child: const Text('Dùng giá gốc'),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Result<Json>>(
    future: _future,
    builder: (_, snapshot) {
      final result = snapshot.data;
      if (result case Err(:final error)) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(error.message),
              TextButton(onPressed: () => setState(() => _future = _load()), child: const Text('Thử lại')),
            ],
          ),
        );
      }
      if (result is! Ok<Json>) return const SkeletonList.cards(count: 3, lines: 4);
      final item = result.value;
      return ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Text(unitLabel(item['label']), style: Theme.of(context).textTheme.titleMedium),
          Text("${widget.code} · Cho 1 ${unitLabel(item['unit'])}"),
          if (item['note'] != null) Text(item['note']),
          for (final r in item['resources'] as List) _resource(r, item['region']),
        ],
      );
    },
  );
}

class _PriceDialog extends StatefulWidget {
  const _PriceDialog(this.resource, this.current);
  final Json resource;
  final Json? current;
  @override
  State<_PriceDialog> createState() => _PriceDialogState();
}

class _PriceDialogState extends State<_PriceDialog> {
  late final Json _base = widget.current ?? widget.resource['unitPrice'];
  late final _fields = [
    for (final key in ['min', 'median', 'max', 'reason']) TextEditingController(text: "${_base[key] ?? ''}"),
  ];
  late bool _three = widget.current != null && _base['min'] != _base['max'];
  String? _error;

  @override
  void dispose() {
    for (final c in _fields) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    int? value(int i) => int.tryParse(_fields[_three ? i : 1].text.trim().replaceAll(RegExp(r'[.\s,]'), ''));
    final low = value(0), mid = value(1), high = value(2), reason = _fields[3].text.trim();
    if (low == null || mid == null || high == null || low < 0 || mid < low || high < mid || reason.isEmpty) {
      setState(() => _error = 'Nhập giá hợp lệ, thấp ≤ giữa ≤ cao và ghi lý do.');
      return;
    }
    Navigator.pop(context, <String, dynamic>{'min': low, 'median': mid, 'max': high, 'reason': reason});
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.resource['name']),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Nhập 3 mức'),
          value: _three,
          onChanged: (v) => setState(() => _three = v),
        ),
        for (final (i, label) in ['Thấp', _three ? 'Giữa' : 'Đơn giá', 'Cao'].indexed)
          if (_three || i == 1)
            TextField(
              controller: _fields[i],
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: "$label (đ/${unitLabel(widget.resource['unit'])})"),
            ),
        TextField(
          controller: _fields[3],
          decoration: const InputDecoration(labelText: 'Lý do (bắt buộc)'),
        ),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
      FilledButton(onPressed: _save, child: const Text('Lưu')),
    ],
  );
}
