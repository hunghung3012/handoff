import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/injector.dart';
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
  List<Project> _items = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await _repo.list();
    setState(() => r.when(ok: (v) => (_items = v, _error = null), err: (e) => _error = e.message));
  }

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
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Tạo + gửi lời mời')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final r = await _repo.create(clientId: selected.id, name: name.text, address: address.text);
    if (!mounted) return;
    r.when(
      ok: (_) => _load(),
      err: (e) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message))),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: RefreshIndicator(
          onRefresh: _load,
          child: ListView(children: [
            if (_error != null) ListTile(leading: const Icon(Icons.error_outline), title: Text(_error!)),
            if (_items.isEmpty && _error == null) const ListTile(title: Text('Chưa có dự án.')),
            for (final p in _items)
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
            ? FloatingActionButton(onPressed: _create, child: const Icon(Icons.add))
            : null,
      );
}
