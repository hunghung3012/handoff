import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/maps/maps.dart';
import '../../clients/data/clients_repository.dart';
import '../../clients/domain/client.dart';
import '../data/projects_repository.dart';
import '../domain/project.dart';
import 'project_detail_screen.dart' show projectStatusLabel;

/// Danh sách dự án. Thợ có nút tạo dự án (B1).
class ProjectsScreen extends StatefulWidget {
  const ProjectsScreen({super.key, required this.canCreate});
  final bool canCreate;

  @override
  State<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState extends State<ProjectsScreen> {
  final _repo = getIt<ProjectsRepository>();
  late final _loader = AsyncLoader<List<Project>>(
    _repo.list,
    cacheKey: 'projects',
    cache: getIt<SwrCache>(),
    tasks: getIt<BackgroundTasks>(),
    label: 'Tải dự án',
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

  Future<void> _create() async {
    final clients = await getIt<ClientsRepository>().list();
    final list = clients.when(ok: (v) => v, err: (_) => <Client>[]);
    if (!mounted) return;
    if (list.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Thêm khách hàng trước')));
      return;
    }
    Client selected = list.first;
    final name = TextEditingController(), address = TextEditingController();
    Place? place;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Tạo dự án'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<Client>(
              initialValue: selected,
              decoration: const InputDecoration(labelText: 'Khách hàng'),
              items: [for (final c in list) DropdownMenuItem(value: c, child: Text(c.name))],
              onChanged: (c) => set(() => selected = c ?? selected),
            ),
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Tên dự án')),
            TextField(controller: address, decoration: const InputDecoration(labelText: 'Địa chỉ')),
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(spacing: 4, children: [
                for (final (gps, icon, text) in const [
                  (false, Icons.map_outlined, 'Chọn trên bản đồ'),
                  (true, Icons.my_location, 'Lấy vị trí hiện tại'),
                ])
                  TextButton.icon(
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact, textStyle: Theme.of(ctx).textTheme.bodySmall),
                    icon: Icon(icon, size: 16),
                    label: Text(text),
                    onPressed: () async {
                      final p = await pickLocation(ctx, initial: place, startWithGps: gps, title: 'Vị trí công trình');
                      if (p == null) return;
                      set(() {
                        place = p;
                        address.text = p.addressText;
                      });
                    },
                  ),
              ]),
            ),
            if (place != null)
              Text('📍 ${place!.point.format(5)}',
                  style: Theme.of(ctx).textTheme.bodySmall),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Tạo + gửi lời mời')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final r = await _repo.create(
      clientId: selected.id,
      name: name.text,
      address: address.text,
      location: place,
    );
    if (!mounted) return;
    r.when(
      ok: (_) => _load(),
      err: (e) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message))),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: AsyncView(
          loader: _loader,
          skeleton: const SkeletonList.tiles(),
          isEmpty: (items) => items.isEmpty,
          empty: EmptyState(
            icon: Icons.home_work_outlined,
            message: widget.canCreate ? 'Chưa có dự án. Tạo dự án đầu tiên để mời khách.' : 'Chưa có dự án. Chấp nhận lời mời của thợ để xem dự án.',
            actionLabel: widget.canCreate ? 'Tạo dự án' : null,
            onAction: widget.canCreate ? _create : null,
          ),
          builder: (_, items) => ListView(children: [
            for (final p in items)
              ListTile(
                leading: const Icon(Icons.home_work_outlined),
                title: Text(p.name),
                subtitle: Text(p.address),
                trailing: Chip(label: Text(p.clientUid == null ? 'chờ khách' : projectStatusLabel[p.status] ?? p.status)),
                onTap: () => context
                    .push('/projects/${p.id}?name=${Uri.encodeQueryComponent(p.name)}')
                    .then((_) => _load()),
              ),
          ]),
        ),
        floatingActionButton: widget.canCreate
            ? FloatingActionButton(heroTag: 'fab-projects', onPressed: _create, child: const Icon(Icons.add))
            : null,
      );
}
