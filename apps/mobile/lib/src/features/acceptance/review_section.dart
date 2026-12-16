import 'package:flutter/material.dart';

import '../../common/common.dart';
import '../../core/di/injector.dart';
import '../../core/network/api_client.dart';
import '../../core/result/result.dart';

typedef Json = Map<String, dynamic>;

/// H4: đánh giá thợ.
class ReviewRepository {
  ReviewRepository(this._api);
  final ApiClient _api;

  Future<Result<Json?>> get(String projectId) =>
      _api.get('/v1/projects/$projectId/review', (j) => (j as Json)['review'] as Json?);

  Future<Result<Json>> save(String projectId, Json body) => _api.put('/v1/projects/$projectId/review', body, (j) => j as Json);

  Future<Result<Json>> reply(String projectId, String text) =>
      _api.post('/v1/projects/$projectId/review/reply', {'reply': text}, (j) => j as Json);
}

/// Hàng sao (chỉ xem, hoặc chọn khi có [onChanged]).
class StarRating extends StatelessWidget {
  const StarRating({super.key, required this.value, this.onChanged, this.size = 24, this.keyPrefix = 'star'});
  final int value;
  final ValueChanged<int>? onChanged;
  final double size;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 1; i <= 5; i++)
          InkWell(
            key: Key('$keyPrefix-$i'),
            onTap: onChanged == null ? null : () => onChanged!(i),
            child: Icon(i <= value ? Icons.star : Icons.star_border, size: size, color: Colors.amber.shade700),
          ),
      ]);
}

class ReviewSection extends StatefulWidget {
  const ReviewSection({super.key, required this.projectId, required this.isContractor, this.repo, this.tasks});
  final String projectId;
  final bool isContractor;
  final ReviewRepository? repo;
  final BackgroundTasks? tasks;

  @override
  State<ReviewSection> createState() => _ReviewSectionState();
}

class _ReviewSectionState extends State<ReviewSection> {
  late final _repo = widget.repo ?? getIt<ReviewRepository>();
  late final _loader = AsyncLoader<Json?>(() => _repo.get(widget.projectId), tasks: widget.tasks ?? getIt<BackgroundTasks>(), label: 'Tải đánh giá');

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

  Future<void> _edit(Json? cur) async {
    final body = await showDialog<Json>(context: context, builder: (_) => _ReviewDialog(initial: cur));
    if (body == null || !mounted) return;
    final r = await _repo.save(widget.projectId, body);
    if (!mounted) return;
    context.toast(r.when(ok: (_) => 'Đã lưu đánh giá', err: (e) => e.message));
    await _loader.load();
  }

  Future<void> _reply() async {
    final c = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Trả lời đánh giá'),
        content: TextField(controller: c, maxLines: 3, decoration: const InputDecoration(hintText: 'Chỉ trả lời được 1 lần')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Gửi')),
        ],
      ),
    );
    c.dispose();
    if (text == null || text.isEmpty || !mounted) return;
    final r = await _repo.reply(widget.projectId, text);
    if (!mounted) return;
    context.toast(r.when(ok: (_) => 'Đã trả lời', err: (e) => e.message));
    await _loader.load();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Đánh giá thợ', style: Theme.of(context).textTheme.titleMedium),
        // Nằm trong ListView của tab nghiệm thu: không dùng AsyncView (có vùng cuộn riêng).
        ValueListenableBuilder(
          valueListenable: _loader,
          builder: (_, st, _) {
            if (!st.loaded) return const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: LinearProgressIndicator());
            // Không có đánh giá cũng là dữ liệu hợp lệ (null) → lỗi chỉ xét st.error.
            if (st.error case final e?) return ErrorState(message: e.message, onRetry: _loader.load);
            final r = st.data;
            if (r == null) {
              return widget.isContractor
                  ? const ListTile(title: Text('Khách chưa đánh giá.'))
                  : Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.tonalIcon(
                        key: const Key('review-create'),
                        onPressed: () => _edit(null),
                        icon: const Icon(Icons.star_outline),
                        label: const Text('Đánh giá thợ'),
                      ),
                    );
            }
            return Card(
              child: ListTile(
                title: StarRating(value: r['rating'] as int, keyPrefix: 'shown'),
                subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text([
                    if (r['quality'] != null) 'Chất lượng ${r['quality']}/5',
                    if (r['punctuality'] != null) 'Đúng hẹn ${r['punctuality']}/5',
                    if (r['communication'] != null) 'Trao đổi ${r['communication']}/5',
                  ].join(' · ')),
                  if (r['comment'] != null) Text('"${r['comment']}"'),
                  if (r['reply'] != null) Text('Thợ trả lời: ${r['reply']}', style: Theme.of(context).textTheme.bodySmall),
                ]),
                trailing: switch ((widget.isContractor, r['reply'] == null)) {
                  (false, _) => TextButton(key: const Key('review-edit'), onPressed: () => _edit(r), child: const Text('Sửa')),
                  (true, true) => TextButton(key: const Key('review-reply'), onPressed: _reply, child: const Text('Trả lời')),
                  _ => null,
                },
              ),
            );
          },
        ),
      ]);
}

class _ReviewDialog extends StatefulWidget {
  const _ReviewDialog({this.initial});
  final Json? initial;
  @override
  State<_ReviewDialog> createState() => _ReviewDialogState();
}

class _ReviewDialogState extends State<_ReviewDialog> {
  late int _rating = widget.initial?['rating'] as int? ?? 0;
  late final Map<String, int?> _sub = {
    for (final k in const ['quality', 'punctuality', 'communication']) k: widget.initial?[k] as int?,
  };
  late final _comment = TextEditingController(text: widget.initial?['comment'] as String? ?? '');
  static const _labels = {'quality': 'Chất lượng', 'punctuality': 'Đúng hẹn', 'communication': 'Trao đổi'};

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Đánh giá thợ'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Chung (bắt buộc)'),
            StarRating(value: _rating, size: 32, keyPrefix: 'rating', onChanged: (v) => setState(() => _rating = v)),
            for (final e in _labels.entries) ...[
              const SizedBox(height: 8),
              Text('${e.value} (tuỳ chọn)'),
              StarRating(value: _sub[e.key] ?? 0, keyPrefix: e.key, onChanged: (v) => setState(() => _sub[e.key] = v)),
            ],
            TextField(controller: _comment, maxLines: 3, decoration: const InputDecoration(labelText: 'Nhận xét (tuỳ chọn)')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
          FilledButton(
            key: const Key('review-save'),
            onPressed: _rating == 0
                ? null
                : () => Navigator.pop(context, <String, dynamic>{
                      'rating': _rating,
                      for (final e in _sub.entries)
                        if (e.value != null) e.key: e.value,
                      if (_comment.text.trim().isNotEmpty) 'comment': _comment.text.trim(),
                    }),
            child: const Text('Lưu'),
          ),
        ],
      );
}
