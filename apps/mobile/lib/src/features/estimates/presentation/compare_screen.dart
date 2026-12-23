import 'package:flutter/material.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../data/estimates_repository.dart';
import 'work_labels.dart';

/// C4: so 2–4 phương án (dự toán) theo từng hạng mục + tổng, ở mức giá thấp / trung vị / cao.
/// Chênh so với phương án đầu do estimator tính; app chỉ hiển thị.
class CompareScreen extends StatefulWidget {
  const CompareScreen({super.key, required this.projectId, required this.estimateIds, this.repo, this.tasks});
  final String projectId;
  final List<String> estimateIds;
  final EstimatesRepository? repo;
  final BackgroundTasks? tasks;

  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<CompareScreen> {
  late final _repo = widget.repo ?? getIt<EstimatesRepository>();
  String _tier = 'median';
  late final _loader = AsyncLoader<Json>(
    () => _repo.compare(widget.projectId, widget.estimateIds, tier: _tier),
    tasks: widget.tasks ?? getIt<BackgroundTasks>(),
    label: 'So sánh phương án',
  );

  @override
  void initState() {
    super.initState();
    _loader.load();
  }

  @override
  void dispose() {
    _loader.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('So sánh phương án')),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'min', label: Text('Giá thấp')),
                ButtonSegment(value: 'median', label: Text('Trung vị')),
                ButtonSegment(value: 'max', label: Text('Giá cao')),
              ],
              selected: {_tier},
              onSelectionChanged: (s) {
                setState(() => _tier = s.first);
                _loader.load();
              },
            ),
          ),
          Expanded(
            child: AsyncView(
              loader: _loader,
              skeleton: const SkeletonList.cards(count: 2, lines: 4),
              builder: (_, d) => _table(context, d),
            ),
          ),
        ]),
      );

  Widget _diff(BuildContext context, num? d) {
    if (d == null || d == 0) return const SizedBox.shrink();
    final up = d > 0;
    return Text('${up ? '+' : '−'}${vnd(d.abs())}',
        style: TextStyle(fontSize: 12, color: up ? Colors.red.shade700 : Colors.green.shade700));
  }

  Widget _table(BuildContext context, Json d) {
    final opts = (d['options'] as List).cast<Json>();
    final cheapest = d['cheapest'] as int;
    final totals = (d['totalsVnd'] as List).cast<num>();
    final tDiffs = (d['totalDiffsVnd'] as List).cast<num>();
    final pcts = (d['totalDiffPcts'] as List).cast<String?>();
    Widget cell(Widget child) => Padding(padding: const EdgeInsets.all(8), child: child);
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 24),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          border: TableBorder(horizontalInside: BorderSide(color: Theme.of(context).dividerColor)),
          children: [
            TableRow(children: [
              cell(const Text('Hạng mục', style: TextStyle(fontWeight: FontWeight.bold))),
              for (final (i, o) in opts.indexed)
                cell(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(o['name'] as String, style: const TextStyle(fontWeight: FontWeight.bold)),
                  if (i == 0) Text('(gốc để so)', style: Theme.of(context).textTheme.bodySmall),
                  if (o['stalePrices'] == true) Text('giá cũ', style: TextStyle(fontSize: 12, color: Colors.orange.shade800)),
                ])),
            ]),
            for (final r in (d['rows'] as List).cast<Json>())
              TableRow(children: [
                cell(ConstrainedBox(constraints: const BoxConstraints(maxWidth: 200), child: Text(unitLabel(r['label'])))),
                for (var i = 0; i < opts.length; i++)
                  cell(ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 180),
                    child: (r['amountsVnd'] as List)[i] == null
                        ? Text('—', style: Theme.of(context).textTheme.bodySmall)
                        : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(vnd((r['amountsVnd'] as List)[i] as num)),
                            if (i > 0) _diff(context, (r['diffsVnd'] as List)[i] as num?),
                            if ((r['details'] as List)[i] != null)
                              Text((r['details'] as List)[i] as String, style: Theme.of(context).textTheme.bodySmall),
                          ]),
                  )),
              ]),
            TableRow(
              decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest),
              children: [
                cell(const Text('Tổng (gồm chi phí chung, lợi nhuận, VAT)', style: TextStyle(fontWeight: FontWeight.bold))),
                for (var i = 0; i < opts.length; i++)
                  cell(Column(key: Key('total-$i'), crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(vnd(totals[i]), style: const TextStyle(fontWeight: FontWeight.bold)),
                    if (i > 0) _diff(context, tDiffs[i]),
                    if (i > 0 && pcts[i] != null) Text('${pcts[i]}%', style: Theme.of(context).textTheme.bodySmall),
                    if (i == cheapest) const Chip(label: Text('Rẻ nhất'), visualDensity: VisualDensity.compact),
                  ])),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
