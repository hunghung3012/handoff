import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../common/common.dart';
import '../../core/di/injector.dart';
import '../../core/network/api_client.dart';
import '../../core/result/result.dart';

typedef Json = Map<String, dynamic>;

/// J1: quản trị nạp công bố giá Sở XD. Gateway kiểm quyền (ADMIN_UIDS / vai admin), estimator đọc PDF + tính giá.
class AdminRepository {
  AdminRepository(this._api);
  final ApiClient _api;

  Future<Result<bool>> isAdmin() => _api.get('/v1/admin/me', (j) => (j as Json)['admin'] == true);

  Future<Result<List<Json>>> priceTables() =>
      _api.get('/v1/admin/price-tables', (j) => [for (final t in (j as Json)['items'] as List) t as Json]);

  /// apply=false: xem trước (estimator rollback, không đổi gì). apply=true: ghi bảng giá + dựng lại vật liệu C1.
  Future<Result<Json>> importPrices({
    required Map<String, String> fields,
    required List<(Uint8List, String)> pdfs,
    required bool apply,
    void Function(double)? onProgress,
  }) =>
      _api.upload(
        '/v1/admin/price-imports',
        fields: {...fields, 'apply': '$apply'},
        files: [for (final (b, n) in pdfs) (b, n)],
        onProgress: onProgress,
        parse: (j) => j as Json,
      );
}

class AdminPricesScreen extends StatefulWidget {
  const AdminPricesScreen({super.key, this.repo, this.tasks, this.pickPdfs});
  final AdminRepository? repo;
  final BackgroundTasks? tasks;

  /// Test truyền hàm giả; mặc định FilePicker (chỉ .pdf).
  final Future<List<(Uint8List, String)>> Function()? pickPdfs;

  @override
  State<AdminPricesScreen> createState() => _AdminPricesScreenState();
}

class _AdminPricesScreenState extends State<AdminPricesScreen> {
  late final _repo = widget.repo ?? getIt<AdminRepository>();
  late final _tasks = widget.tasks ?? getIt<BackgroundTasks>();
  late final _tables = AsyncLoader<List<Json>>(_repo.priceTables, tasks: _tasks, label: 'Tải bảng giá');

  final _f = {
    'region': TextEditingController(text: 'ha-noi'),
    'period': TextEditingController(),
    'asOf': TextEditingController(),
    'issuer': TextEditingController(text: 'Sở Xây dựng Hà Nội'),
    'docNo': TextEditingController(),
    'issuedOn': TextEditingController(),
  };
  static const _labels = {
    'region': 'Khu vực (vd. ha-noi)',
    'period': 'Kỳ giá (vd. 2026Q4)',
    'asOf': 'Giá tính đến ngày (YYYY-MM-DD)',
    'issuer': 'Cơ quan công bố',
    'docNo': 'Số văn bản (tuỳ chọn)',
    'issuedOn': 'Ngày ban hành (YYYY-MM-DD, tuỳ chọn)',
  };
  final List<(Uint8List, String)> _pdfs = [];

  /// Kết quả xem trước của đúng bộ file + thông tin hiện tại; đổi gì thì phải xem trước lại.
  Json? _preview;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tables.load();
    for (final c in _f.values) {
      c.addListener(() => setState(() => _preview = null));
    }
  }

  @override
  void dispose() {
    _tables.dispose();
    for (final c in _f.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<List<(Uint8List, String)>> _pickDefault() async {
    final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf']);
    return [for (final f in files) (await f.readAsBytes(), f.name)];
  }

  Future<void> _pick() async {
    final picked = await (widget.pickPdfs ?? _pickDefault)();
    if (picked.isEmpty) return;
    setState(() {
      _pdfs.addAll(picked);
      _preview = null;
    });
  }

  Map<String, String> get _fields => {
        for (final e in _f.entries)
          if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
        'titles': jsonEncode([for (final (_, n) in _pdfs) n.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '')]),
      };

  Future<void> _run({required bool apply}) async {
    setState(() => _busy = true);
    final r = await _tasks.run(
      apply ? 'Nạp bảng giá' : 'Đọc PDF công bố giá',
      (onProgress) => _repo.importPrices(fields: _fields, pdfs: _pdfs, apply: apply, onProgress: onProgress),
      success: (v) => apply ? 'Đã nạp bảng giá ${v['tableId']}' : 'Đã đọc xong, kiểm tra rồi bấm Nạp',
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (r case Ok(:final value)) {
        if (apply) {
          _preview = null;
          _pdfs.clear();
        } else {
          _preview = value;
        }
      }
    });
    if (apply && r is Ok) await _tables.load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Nạp công bố giá Sở XD')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Text('Đọc bảng giá trong PDF, tính khoảng giá theo quy tắc ở data/catalog/catalog.json. '
              'Bấm "Xem trước" để kiểm tra, chưa ghi gì; đúng rồi mới "Nạp".',
              style: Theme.of(context).textTheme.bodySmall),
          for (final (i, e) in _f.entries.indexed) ...[
            if (i > 0) const SizedBox(height: UIConst.fieldGap),
            TextField(key: Key('admin-${e.key}'), controller: e.value, decoration: InputDecoration(labelText: _labels[e.key])),
          ],
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (final (i, (b, n)) in _pdfs.indexed)
              InputChip(
                label: Text('$n · ${(b.length / 1024 / 1024).toStringAsFixed(1)} MB'),
                onDeleted: () => setState(() {
                  _pdfs.removeAt(i);
                  _preview = null;
                }),
              ),
            OutlinedButton.icon(
              key: const Key('admin-pick'),
              onPressed: _busy ? null : _pick,
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Chọn PDF'),
            ),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            FilledButton.tonal(
              key: const Key('admin-preview'),
              onPressed: _busy || _pdfs.isEmpty ? null : () => _run(apply: false),
              child: const Text('Xem trước'),
            ),
            const SizedBox(width: 8),
            FilledButton(
              key: const Key('admin-apply'),
              onPressed: _busy || _preview == null ? null : () => _run(apply: true),
              child: const Text('Nạp'),
            ),
          ]),
          if (_preview != null) _summary(_preview!),
          const Divider(height: 32),
          Text('Bảng giá đã nạp', style: Theme.of(context).textTheme.titleMedium),
          AsyncView(
            loader: _tables,
            skeleton: const SkeletonList.tiles(count: 2),
            isEmpty: (v) => v.isEmpty,
            empty: const EmptyState(message: 'Chưa có bảng giá nào.'),
            builder: (_, items) => Column(children: [
              for (final t in items)
                ListTile(
                  dense: true,
                  title: Text('${t['id']} · tính đến ${t['asOf']}'),
                  subtitle: Text('${t['published']} giá công bố, ${t['provisional']} giá tạm · ${t['note'] ?? ''}'),
                ),
            ]),
          ),
        ]),
      );

  Widget _summary(Json s) {
    final style = Theme.of(context).textTheme.bodySmall;
    return Card(
      key: const Key('admin-summary'),
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Bảng giá ${s['tableId']} (xem trước, chưa ghi)', style: Theme.of(context).textTheme.titleSmall),
          for (final d in (s['documents'] as List).cast<Json>()) Text('• ${d['title']}: ${d['rows']} dòng, ${d['priced']} đọc được giá'),
          const SizedBox(height: 6),
          for (final p in (s['prices'] as List).cast<Json>())
            Text('${p['resourceId']}: ${vnd(p['min'] as num)} / ${vnd(p['median'] as num)} / ${vnd(p['max'] as num)} '
                '(${p['kept']} sp, bỏ ${p['dropped']})'),
          if ((s['unmatchedRules'] as List).isNotEmpty)
            Text('Không khớp dòng nào: ${(s['unmatchedRules'] as List).join(', ')} → dùng giá tạm nếu có', style: style),
          if ((s['provisional'] as List).isNotEmpty) Text('Giá tạm: ${(s['provisional'] as List).join(', ')}', style: style),
          if ((s['missingResources'] as List).isNotEmpty)
            Text('Công việc còn thiếu giá: ${(s['missingResources'] as List).join(', ')}',
                style: style?.copyWith(color: Theme.of(context).colorScheme.error)),
        ]),
      ),
    );
  }
}
