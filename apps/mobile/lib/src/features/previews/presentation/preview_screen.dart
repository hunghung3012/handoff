import 'package:flutter/material.dart';

import '../../../common/common.dart';
import '../../../core/config/app_config.dart';
import '../../../core/di/injector.dart';
import '../../../core/result/result.dart';
import '../../rooms/domain/room.dart';
import '../data/previews_repository.dart';
import '../domain/preview.dart';

/// C3: chọn 1 ảnh của khu vực + mẫu cho sàn / tường / trần → ảnh phòng sau khi đổi vật liệu (đúng tỉ lệ),
/// kéo vạch để so trước/sau. Thợ và khách đều dùng được. Chỉ để xem, không đổi dự toán.
class PreviewScreen extends StatefulWidget {
  const PreviewScreen({super.key, required this.projectId, required this.room, required this.photos, this.repo, this.tasks});
  final String projectId;

  /// Test truyền bản giả; mặc định lấy từ getIt.
  final PreviewsRepository? repo;
  final BackgroundTasks? tasks;
  final Room room;

  /// Ảnh chụp của khu vực (không gồm ảnh xem trước).
  final List<PhotoRef> photos;

  @override
  State<PreviewScreen> createState() => _PreviewScreenState();
}

class _PreviewScreenState extends State<PreviewScreen> {
  late final _repo = widget.repo ?? getIt<PreviewsRepository>();
  late final _tasks = widget.tasks ?? getIt<BackgroundTasks>();

  late final _loader = AsyncLoader<({List<TextureSample> textures, List<Preview> history})>(
    _fetch,
    cacheKey: 'previews:${widget.projectId}:${widget.room.id}',
    cache: widget.repo == null ? getIt<SwrCache>() : null,
    tasks: _tasks,
    label: 'Tải mẫu vật liệu',
  );

  late String? _photoId = widget.photos.isEmpty ? null : widget.photos.first.id;
  final Map<String, String> _picked = {};
  Preview? _current;
  bool _running = false;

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

  Future<Result<({List<TextureSample> textures, List<Preview> history})>> _fetch() async {
    final (t, h) = await (_repo.textures(), _repo.list(widget.projectId, roomId: widget.room.id)).wait;
    return switch ((t, h)) {
      (Ok(value: final tx), Ok(value: final hs)) => Ok((textures: tx, history: hs)),
      (Err(:final error), _) || (_, Err(:final error)) => Err(error),
    };
  }

  Future<void> _run() async {
    final photoId = _photoId;
    if (photoId == null || _picked.isEmpty) return;
    setState(() => _running = true);
    final r = await _tasks.run(
      'Xem trước vật liệu "${widget.room.name}"',
      (_) async => switch (await _repo.create(widget.projectId, photoId: photoId, surfaces: Map.of(_picked))) {
        Ok(value: final v) => await _repo.waitDone(v.id),
        final Err<Preview> e => e,
      },
      success: (_) => 'Đã có ảnh xem trước',
      retryable: false,
    );
    if (!mounted) return;
    setState(() {
      _running = false;
      if (r is Ok<Preview>) _current = r.value;
    });
    await _loader.load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('Xem trước · ${widget.room.name}')),
        body: AsyncView(
          loader: _loader,
          skeleton: const SkeletonList.cards(lines: 3, thumbs: true),
          builder: (_, d) => ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 24), children: [
            if (_current != null) ...[_result(_current!), const SizedBox(height: 16)],
            _section('1. Ảnh khu vực'),
            if (widget.photos.isEmpty)
              const Text('Khu vực chưa có ảnh. Chụp ảnh đo trước (thấy sàn, tường, trần).')
            else
              SizedBox(
                height: 84,
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (final p in widget.photos) _photoTile(p),
                ]),
              ),
            const SizedBox(height: 12),
            _section('2. Vật liệu'),
            for (final s in const ['floor', 'wall', 'ceiling']) _surfaceRow(s, d.textures),
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const Key('preview-run'),
              onPressed: _running || _photoId == null || _picked.isEmpty ? null : _run,
              icon: const Icon(Icons.auto_fix_high),
              label: Text(_running ? 'Đang dán vật liệu…' : 'Xem trước'),
            ),
            const SizedBox(height: 4),
            Text('Ảnh đã đo thì ra sau vài giây; ảnh mới mất khoảng 1 phút.', style: Theme.of(context).textTheme.bodySmall),
            if (d.history.isNotEmpty) ...[
              const SizedBox(height: 16),
              _section('Đã thử'),
              for (final v in d.history) _historyTile(v),
            ],
          ]),
        ),
      );

  Widget _section(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(t, style: Theme.of(context).textTheme.titleSmall),
      );

  Widget _photoTile(PhotoRef p) {
    final on = p.id == _photoId;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        onTap: () => setState(() => _photoId = p.id),
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: on ? Theme.of(context).colorScheme.primary : Colors.transparent, width: 3),
            borderRadius: BorderRadius.circular(8),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: Image.network(p.thumbUrl, width: 78, height: 78, fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox(width: 78, child: Icon(Icons.broken_image_outlined))),
          ),
        ),
      ),
    );
  }

  Widget _surfaceRow(String surface, List<TextureSample> all) {
    final options = all.where((t) => t.surfaces.contains(surface)).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 52, child: Padding(padding: const EdgeInsets.only(top: 10), child: Text(surfaceLabels[surface]!))),
        Expanded(
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            ChoiceChip(
              label: const Text('Giữ nguyên'),
              selected: _picked[surface] == null,
              onSelected: (_) => setState(() => _picked.remove(surface)),
            ),
            for (final t in options)
              ChoiceChip(
                key: Key('texture-$surface-${t.id}'),
                avatar: CircleAvatar(
                  backgroundImage: NetworkImage('${AppConfig.apiBaseUrl}${t.imageUrl}'),
                  onBackgroundImageError: (_, _) {},
                ),
                label: Text(t.name),
                tooltip: t.tileCm == null ? null : 'Viên ${t.tileCm!.join('×')} cm',
                selected: _picked[surface] == t.id,
                onSelected: (_) => setState(() => _picked[surface] = t.id),
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _result(Preview v) {
    final before = v.before, after = v.after;
    if (before == null || after == null) return const SizedBox.shrink();
    Widget img(String url) => Image.network(url, fit: BoxFit.contain,
        errorBuilder: (_, _, _) => const Center(child: Icon(Icons.broken_image_outlined)));
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(height: 380, child: BeforeAfterSlider(before: img(before.url), after: img(after.url))),
        Padding(
          padding: const EdgeInsets.all(10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(v.summary, style: Theme.of(context).textTheme.titleSmall),
            Text(
              [for (final a in v.applied) '${surfaceLabels[a.surface]} phủ ${a.coveragePct.toStringAsFixed(0)}% ảnh'].join(' · '),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            for (final n in v.notes) Text('• $n', style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
      ]),
    );
  }

  Widget _historyTile(Preview v) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            width: 56,
            height: 56,
            child: v.after == null
                ? Icon(v.isProcessing ? Icons.hourglass_top : Icons.error_outline)
                : Image.network(v.after!.thumbUrl, fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined)),
          ),
        ),
        title: Text(v.summary),
        subtitle: Text(switch (v.status) {
          'done' => 'Bấm để so trước/sau',
          'failed' => 'Lỗi: ${v.error ?? ''}',
          _ => 'Đang dán vật liệu…',
        }),
        onTap: v.isDone ? () => setState(() => _current = v) : null,
      );
}
