import 'package:flutter/material.dart';

import '../../../common/common.dart';
import '../../../common/widgets/ai/chat/ai_before_after_card.dart';
import '../../../core/di/injector.dart';
import '../data/assistant_repository.dart';
import '../domain/assistant.dart';
import 'proposal_editor_screen.dart';

/// C5 (khách): đề xuất vật liệu thợ đã chốt gửi: ảnh minh hoạ + danh sách (chỉ xem).
class ProposalsTab extends StatefulWidget {
  const ProposalsTab({super.key, required this.projectId, this.repo, this.tasks});
  final String projectId;
  final AssistantRepository? repo;
  final BackgroundTasks? tasks;

  @override
  State<ProposalsTab> createState() => _ProposalsTabState();
}

class _ProposalsTabState extends State<ProposalsTab> {
  late final _repo = widget.repo ?? getIt<AssistantRepository>();
  late final _loader = AsyncLoader<List<Conversation>>(() => _repo.list(widget.projectId),
      tasks: widget.tasks ?? getIt<BackgroundTasks>(), label: 'Tải đề xuất vật liệu');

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

  /// C5 [5]: khách xem kết quả thành công gần nhất, không có thao tác vẽ.
  Widget? _image(Conversation c) {
    final item = c.images.where((i) => i.image != null && (i.status == 'done' || i.status == null)).lastOrNull;
    final img = item?.image;
    if (item == null || img == null) return null;
    if (item.source case final source?) {
      return AiBeforeAfterCard(
        before: source.url ?? source.thumbUrl,
        after: img.url ?? img.thumbUrl,
        caption: item.caption,
      );
    }
    return Image.network(img.url ?? img.thumbUrl, height: 200, width: double.infinity, fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const SizedBox(height: 60, child: Center(child: Icon(Icons.broken_image_outlined))));
  }

  @override
  Widget build(BuildContext context) => AsyncView(
        loader: _loader,
        skeleton: const SkeletonList.cards(count: 2, lines: 3, thumbs: true),
        isEmpty: (v) => v.isEmpty,
        empty: const EmptyState(message: 'Thợ chưa gửi đề xuất vật liệu.', icon: Icons.palette_outlined),
        builder: (_, items) => ListView(padding: const EdgeInsets.all(12), children: [
          for (final c in items)
            Card(
              key: Key('proposal-${c.id}'),
              clipBehavior: Clip.antiAlias,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                ?_image(c),
                ListTile(
                  title: Text(c.title ?? 'Đề xuất vật liệu'),
                  subtitle: Text([
                    for (final l in c.proposal.take(4)) '${l.room ?? ''} · ${surfaceVi[l.surface]}: ${l.material?.name ?? l.resourceId}',
                    if (c.proposal.length > 4) '… và ${c.proposal.length - 4} dòng khác',
                  ].join('\n')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => ProposalEditorScreen(projectId: widget.projectId, lines: c.proposal, readOnly: true),
                  )),
                ),
              ]),
            ),
        ]),
      );
}
