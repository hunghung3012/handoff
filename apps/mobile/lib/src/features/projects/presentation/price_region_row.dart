import 'package:flutter/material.dart';
import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../profile/profile_screen.dart';
import '../data/projects_repository.dart';

/// B1 [2.5]: khu vực giá của dự án (tự động theo địa chỉ hoặc thợ chọn).
class PriceRegionRow extends StatefulWidget {
  const PriceRegionRow({super.key, required this.project, this.onChanged});
  final Json project;
  final VoidCallback? onChanged;

  @override
  State<PriceRegionRow> createState() => _PriceRegionRowState();
}

class _PriceRegionRowState extends State<PriceRegionRow> {
  Map<String, String> _cities = {};
  late String _region = widget.project['region'];
  late bool _auto = widget.project['regionSource'] == 'address';
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(PriceRegionRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.project != oldWidget.project) {
      _region = widget.project['region'];
      _auto = widget.project['regionSource'] == 'address';
    }
  }

  Future<void> _load() async {
    setState(() => _error = null);
    final result = await getIt<ProfileRepository>().options();
    if (!mounted) return;
    setState(
      () => result.when(
        ok: (v) {
          _cities = {for (final city in v['regions'] as List) city['id']: city['name']};
        },
        err: (e) => _error = e.message,
      ),
    );
  }

  Future<void> _change() async {
    final selected = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Giá theo'),
        children: [
          for (final e in {'address': 'Tự động theo địa chỉ', ..._cities}.entries)
            ListTile(
              title: Text(e.value),
              trailing: (_auto ? 'address' : _region) == e.key ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(ctx, e.key),
            ),
        ],
      ),
    );
    if (!mounted || selected == null) return;
    setState(() => _busy = true);
    final result = await getIt<ProjectsRepository>().priceRegion(
      widget.project['id'],
      selected == 'address' ? null : selected,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    result.when(
      ok: (p) {
        setState(() {
          _region = p['region'];
          _auto = p['regionSource'] == 'address';
        });
        context.toast('Dự toán làm sau này dùng giá ${_cities[_region]}, dự toán đã lưu không đổi');
        widget.onChanged?.call();
      },
      err: (e) => context.toast(e.message),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return ListTile(
        title: Text(_error!),
        trailing: TextButton(onPressed: _load, child: const Text('Thử lại')),
      );
    }
    if (_cities.isEmpty) return const LinearProgressIndicator();
    return ListTile(
      title: Text('Giá theo: ${_cities[_region] ?? _region}'),
      subtitle: _auto ? const Text('Tự động theo địa chỉ') : null,
      trailing: TextButton(onPressed: _busy ? null : _change, child: const Text('Đổi')),
    );
  }
}
