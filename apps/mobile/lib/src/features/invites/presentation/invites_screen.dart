import 'package:flutter/material.dart';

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
  List<Invite> _items = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await _repo.mine();
    setState(() => r.when(ok: (v) => (_items = v, _error = null), err: (e) => _error = e.message));
  }

  Future<void> _respond(Invite i, bool accept) async {
    final r = accept ? await _repo.accept(i.id) : await _repo.decline(i.id);
    if (!mounted) return;
    final msg = r.when(ok: (_) => accept ? 'Đã vào dự án ${i.projectName}' : 'Đã từ chối', err: (e) => e.message);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    _load();
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: _load,
        child: ListView(children: [
          if (_error != null) ListTile(leading: const Icon(Icons.error_outline), title: Text(_error!)),
          if (_items.isEmpty && _error == null) const ListTile(title: Text('Không có lời mời nào đang chờ.')),
          for (final i in _items)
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
