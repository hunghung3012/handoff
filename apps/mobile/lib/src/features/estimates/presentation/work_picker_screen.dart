import 'dart:async';
import 'package:flutter/material.dart';
import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../data/estimates_repository.dart';
import 'work_labels.dart';
import 'work_detail_sheet.dart';

/// C2 [2.5]: chọn nhiều việc cho 1 khu vực ([roomId]) hoặc cho Việc chung (roomId null).
/// Mở ra thấy việc hay làm; tìm, lọc nhóm, làm mới / sửa chữa. Trả danh sách việc vừa chọn.
class WorkPickerScreen extends StatefulWidget {
  const WorkPickerScreen({super.key, required this.projectId, this.roomId, this.existing = const {}});
  final String projectId;
  final String? roomId;
  final Set<String> existing;

  @override
  State<WorkPickerScreen> createState() => _WorkPickerScreenState();
}

class _WorkPickerScreenState extends State<WorkPickerScreen> {
  final _repo = getIt<EstimatesRepository>();
  final _selected = <String, EstimateSelection>{};
  final _items = <Json>[];
  List<Json> _groups = [];
  Timer? _timer;
  String _q = '';
  String? _group, _kind, _error;
  bool _common = true, _loading = true;
  int _generation = 0, _total = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _reset({bool typing = false}) {
    _timer?.cancel();
    _generation++;
    setState(() {
      _items.clear();
      _error = null;
      _loading = true;
    });
    if (typing) {
      _timer = Timer(const Duration(milliseconds: 350), _load);
    } else {
      _load();
    }
  }

  Future<void> _load() async {
    final version = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await _repo.workItems(
      widget.projectId,
      q: _q,
      group: _group,
      kind: _kind,
      common: _common,
      offset: _items.length,
    );
    if (!mounted || version != _generation) return;
    setState(() {
      _loading = false;
      result.when(
        ok: (data) {
          _items.addAll((data['items'] as List).cast<Json>());
          _total = data['total'] as int;
          _groups = (data['groups'] as List).cast<Json>();
        },
        err: (e) => _error = e.message,
      );
    });
  }

  Widget _chip(String text, {String? group, bool common = false}) => Padding(
    padding: const EdgeInsets.only(right: 6),
    child: ChoiceChip(
      label: Text(text),
      selected: _group == group && _common == common,
      onSelected: (_) {
        _group = group;
        _common = common;
        _reset();
      },
    ),
  );

  Widget _option(Json item, Json surface) {
    final choice = EstimateSelection(
      roomId: widget.roomId,
      code: item['code'],
      label: unitLabel(item['label']),
      unit: item['unit'],
      surface: surface['surface'],
      work: surface['work'],
    );
    final present = widget.existing.contains(choice.key);
    return CheckboxListTile(
      key: ValueKey(choice.key),
      dense: true,
      controlAffinity: ListTileControlAffinity.leading,
      title: Text(present ? '${surfaceLabel[choice.surface]} · Đã chọn' : surfaceLabel[choice.surface]!),
      value: present || _selected.containsKey(choice.key),
      onChanged: present
          ? null
          : (checked) => setState(() {
              if (checked == true) {
                _selected[choice.key] = choice;
              } else {
                _selected.remove(choice.key);
              }
            }),
    );
  }

  Widget _row(Json item) {
    final surfaces = (item['surfaces'] as List).cast<Json>();
    return Card(
      child: Column(
        children: [
          ListTile(
            title: Text(unitLabel(item['label'])),
            subtitle: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                Text("${item['code']} · ${vnd(item['unitPrice'])}/${unitLabel(item['unit'])}"),
                if (item['kind'] == 'repair') const Text('Sửa chữa'),
                if (item['hasEstimated'] == true) const PriceBadge('estimated'),
              ],
            ),
            trailing: const Icon(Icons.info_outline),
            onTap: () => showWorkDetail(context, widget.projectId, item['code']),
          ),
          if (surfaces.isEmpty) _option(item, {'surface': 'other', 'work': item['code']}),
          for (final surface in surfaces) _option(item, surface),
        ],
      ),
    );
  }

  Widget _tail() {
    if (_error != null) {
      return Column(
        children: [
          Text(_error!),
          TextButton(onPressed: _load, child: const Text('Thử lại')),
        ],
      );
    }
    if (_loading) return const LinearProgressIndicator();
    if (_items.isEmpty) return const Center(child: Text('Không có việc nào khớp, thử từ khác'));
    if (_items.length < _total) return TextButton(onPressed: _load, child: const Text('Xem thêm'));
    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppPageHeader(title: 'Chọn việc'),
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          children: [
            TextField(
              key: const Key('work-search'),
              maxLength: 100,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Tìm tên hoặc mã việc',
                counterText: '',
              ),
              onChanged: (v) {
                _q = v.trim();
                if (_q.isNotEmpty) _common = false;
                _reset(typing: true);
              },
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  _chip('Hay làm', common: true),
                  _chip('Tất cả nhóm'),
                  for (final g in _groups) _chip(_common ? g['name'] : "${g['name']} (${g['count']})", group: g['id']),
                ],
              ),
            ),
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'new', label: Text('Làm mới')),
                ButtonSegment(value: 'repair', label: Text('Sửa chữa')),
                ButtonSegment(value: 'all', label: Text('Tất cả')),
              ],
              selected: {_kind ?? 'all'},
              onSelectionChanged: (v) {
                _kind = v.first == 'all' ? null : v.first;
                _reset();
              },
            ),
            Expanded(
              child: _loading && _items.isEmpty
                  ? const SkeletonList.cards(count: 3, lines: 3)
                  : ListView.builder(
                      itemCount: _items.length + 1,
                      itemBuilder: (_, i) => i == _items.length ? _tail() : _row(_items[i]),
                    ),
            ),
            FilledButton.icon(
              onPressed: _selected.isEmpty ? null : () => Navigator.pop(context, _selected.values.toList()),
              icon: const Icon(Icons.add),
              label: Text('Thêm ${_selected.length} việc'),
            ),
          ],
        ),
      ),
    ),
  );
}
