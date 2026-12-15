import 'package:flutter/material.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../data/invites_repository.dart';
import '../domain/invite.dart';

/// A6: khách chấp nhận / từ chối lời mời. Chấp nhận mới vào được dự án (ADR-0003).
class InvitesScreen extends StatefulWidget {
  const InvitesScreen({super.key});
  @override
  State<InvitesScreen> createState() => _InvitesScreenState();
}

class _InvitesScreenState extends State<InvitesScreen> {
  final _repo = getIt<InvitesRepository>();
  late final _loader = AsyncLoader<List<Invite>>(
    _repo.mine,
    cacheKey: 'invites:mine',
    cache: getIt<SwrCache>(),
    tasks: getIt<BackgroundTasks>(),
    label: 'Tải lời mời',
  );

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _loader.dispose();
    super.dispose();
  }

  Future<void> _load() => _loader.load();

  Future<void> _respond(Invite i, bool accept) async {
    final r = accept ? await _repo.accept(i.id) : await _repo.decline(i.id);
    if (!mounted) return;
    final msg = r.when(ok: (_) => accept ? 'Đã vào dự án ${i.projectName}' : 'Đã từ chối', err: (e) => e.message);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    _load();
  }

  @override
  Widget build(BuildContext context) => AsyncView(
        loader: _loader,
        skeleton: const SkeletonList.tiles(count: 3),
        isEmpty: (items) => items.isEmpty,
        empty: const EmptyState(icon: Icons.mail_outline, message: 'Không có lời mời nào đang chờ.'),
        builder: (_, items) => ListView(children: [
          for (final i in items)
            Card(
              child: ListTile(
                title: Text(i.projectName),
                subtitle: Text(i.projectAddress),
                trailing: Wrap(spacing: 8, children: [
                  TextButton(onPressed: () => _respond(i, false), child: const Text('Từ chối')),
                  FilledButton(onPressed: () => _respond(i, true), child: const Text('Chấp nhận')),
                ]),
              ),
            ),
        ]),
      );
}
