import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../domain/client.dart';
import 'clients_cubit.dart';

/// A3: danh sách khách hàng của thợ + thêm khách.
class ClientsScreen extends StatelessWidget {
  const ClientsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => ClientsCubit(getIt())..load(),
      child: BlocBuilder<ClientsCubit, ClientsState>(
        builder: (context, s) => Scaffold(
          body: !s.loaded
              // Chưa tải xong lần nào: khung chờ (hoặc lỗi + Thử lại), KHÔNG nói "chưa có khách hàng".
              ? (s.error != null && !s.loading
                  ? ErrorState(message: s.error!, onRetry: context.read<ClientsCubit>().load)
                  : const SkeletonList.tiles())
              : RefreshIndicator(
                  onRefresh: context.read<ClientsCubit>().load,
                  child: ListView(children: [
                    if (s.error != null) ListTile(leading: const Icon(Icons.error_outline), title: Text(s.error!)),
                    if (s.items.isEmpty && s.error == null)
                      EmptyState(
                        icon: Icons.people_outline,
                        message: 'Chưa có khách hàng.',
                        actionLabel: 'Thêm khách hàng',
                        onAction: () => _showCreate(context),
                      ),
                    for (final c in s.items) _ClientTile(c),
                  ]),
                ),
          floatingActionButton: FloatingActionButton(
            heroTag: 'fab-clients',
            onPressed: () => _showCreate(context),
            child: const Icon(Icons.person_add),
          ),
        ),
      ),
    );
  }

  Future<void> _showCreate(BuildContext context) async {
    final cubit = context.read<ClientsCubit>();
    final name = TextEditingController(), phone = TextEditingController(), email = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Thêm khách hàng'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Tên')),
          TextField(controller: phone, decoration: const InputDecoration(labelText: 'Số điện thoại')),
          TextField(controller: email, decoration: const InputDecoration(labelText: 'Email')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Huỷ')),
          FilledButton(
            onPressed: () async {
              final err = await cubit.create(name: name.text, phone: phone.text, email: email.text);
              if (!ctx.mounted) return;
              if (err == null) {
                Navigator.pop(ctx);
              } else {
                ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(err)));
              }
            },
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
  }
}

class _ClientTile extends StatelessWidget {
  const _ClientTile(this.c);
  final Client c;

  @override
  Widget build(BuildContext context) => ListTile(
        leading: CircleAvatar(child: Text(c.name.characters.first.toUpperCase())),
        title: Text(c.name),
        subtitle: Text([c.phone, c.email].whereType<String>().join(' · ')),
        trailing: c.hasAccount ? const Icon(Icons.verified, color: Colors.green) : null,
      );
}
