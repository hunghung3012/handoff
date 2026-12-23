import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../estimates/presentation/work_labels.dart' show unitLabel;
import '../data/market_repository.dart';
import '../domain/market.dart';
import 'market_item_view.dart';

enum _Menu { source, marketplace, price, province, sort }

/// C8 mục "Thị trường": tra giá tham khảo trên mạng. Chỉ tra khi bấm Tìm (mỗi lần tốn lượt); lọc và sắp xếp chạy trong app.
class MarketScreen extends StatefulWidget {
  const MarketScreen({super.key, this.repo, this.catalog, this.onSaved});
  final MarketRepository? repo;
  final CatalogRepository? catalog;

  /// Vừa lưu 1 món vào Của tôi.
  final VoidCallback? onSaved;

  @override
  State<MarketScreen> createState() => _MarketScreenState();
}

class _MarketScreenState extends State<MarketScreen> {
  late final _repo = widget.repo ?? getIt<MarketRepository>();
  late final _catalog = widget.catalog ?? getIt<CatalogRepository>();
  final _q = TextEditingController();

  MarketConfig _config = const MarketConfig();
  List<RecentSearch> _recent = const [];
  MarketResult? _result;
  MarketFilter _filter = const MarketFilter();
  _Menu? _menu;
  bool _searching = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final (c, r) = await (_repo.config(), _repo.recent()).wait;
    if (!mounted) return;
    setState(() {
      // Thiếu nhóm phổ biến hay tìm gần đây thì vẫn gõ tìm được.
      c.when(ok: (v) => _config = v, err: (_) {});
      r.when(ok: (v) => _recent = v, err: (_) {});
    });
  }

  Future<void> _search([String? query]) async {
    if (_searching) return;
    if (query != null) _q.text = query;
    final q = _q.text.trim();
    if (q.length < 2) {
      context.toast('Gõ tên vật liệu trước đã');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _error = null;
      _result = null;
      _menu = null;
      _filter = const MarketFilter();
    });
    final r = await _repo.search(q);
    if (!mounted) return;
    setState(() {
      _searching = false;
      r.when(
        ok: (v) {
          _result = v;
          _recent = [
            RecentSearch(v.query, v.searchedAt),
            ..._recent.where((x) => x.query.toLowerCase() != v.query.toLowerCase()),
          ].take(10).toList();
        },
        err: (e) => _error = e.message,
      );
    });
  }

  void _backToStart() => setState(() {
    _q.clear();
    _result = null;
    _error = null;
    _menu = null;
  });

  Future<void> _save(BuildContext context, MarketItem m) async {
    if (await saveMarketItem(context, _catalog, m, _result!.searchedAt)) widget.onSaved?.call();
  }

  void _open(MarketItem m) => Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => MarketDetailScreen(item: m, searchedAt: _result!.searchedAt, onSave: (c) => _save(c, m)),
  ));

  void _set(MarketFilter f) => setState(() {
    _filter = f;
    _menu = null;
  });

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 900),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: Row(children: [
            Expanded(
              child: TextField(
                key: const Key('market-q'),
                controller: _q,
                maxLength: 100,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  hintText: 'Tìm vật liệu…',
                  counterText: '',
                  isDense: true,
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(
                    key: const Key('market-clear'),
                    tooltip: 'Xoá, về màn đầu',
                    icon: const Icon(Icons.close),
                    onPressed: _searching ? null : _backToStart,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(key: const Key('market-search'), onPressed: _searching ? null : _search, child: const Text('Tìm')),
          ]),
        ),
        Expanded(child: _body(context)),
      ]),
    ),
  );

  Widget _body(BuildContext context) {
    if (_searching) return const _Loading();
    if (_error != null) {
      return ListView(padding: const EdgeInsets.all(24), children: [
        Text(_error!, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        Center(child: FilledButton.tonal(key: const Key('market-retry'), onPressed: _search, child: const Text('Thử lại'))),
      ]);
    }
    final r = _result;
    if (r == null) return ListView(padding: const EdgeInsets.all(12), children: [..._groups(context), ..._recents(context)]);
    if (r.items.isEmpty) {
      return ListView(padding: const EdgeInsets.all(12), children: [
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Text('Không tìm thấy, thử tên khác', textAlign: TextAlign.center),
        ),
        ..._groups(context),
      ]);
    }
    return _results(context, r);
  }

  // --------------------------------------------------------------------------- màn 1
  List<Widget> _groups(BuildContext context) => _config.groups.isEmpty
      ? const []
      : [
          Text('Nhóm phổ biến', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          for (var i = 0; i < _config.groups.length; i += 2)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                for (final (k, g) in _config.groups.skip(i).take(2).indexed) ...[
                  if (k > 0) const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      key: Key('market-group-${g.label}'),
                      onPressed: () => _search(g.query),
                      child: Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(g.label)),
                    ),
                  ),
                ],
                if (i + 1 >= _config.groups.length) ...[const SizedBox(width: 8), const Expanded(child: SizedBox.shrink())],
              ]),
            ),
        ];

  List<Widget> _recents(BuildContext context) => _recent.isEmpty
      ? const []
      : [
          const SizedBox(height: 12),
          Text('Tìm gần đây', style: Theme.of(context).textTheme.titleSmall),
          for (final x in _recent)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: const Icon(Icons.history),
              title: Text(x.query),
              trailing: Text(shortDate(x.at)),
              onTap: () => _search(x.query),
            ),
        ];

  // --------------------------------------------------------------------------- màn 2
  Widget _results(BuildContext context, MarketResult r) {
    final scheme = Theme.of(context).colorScheme;
    final f = _filter;
    final (:clear, :unclear) = f.apply(r.items);
    final n = clear.length + unclear.length;
    tile(MarketItem m) => _ItemTile(item: m, onTap: () => _open(m), onSave: () => _save(context, m));
    return ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 24), children: [
      _filterBar(),
      if (_menu != null) _menuPanel(context),
      Row(children: [
        Expanded(child: Text('$n món', key: const Key('market-count'))),
        TextButton(key: const Key('market-reset'), onPressed: f.isDefault ? null : () => _set(const MarketFilter()), child: const Text('Xoá lọc')),
      ]),
      if (r.range case final g?)
        Card(
          key: const Key('market-range'),
          color: scheme.secondaryContainer,
          margin: const EdgeInsets.only(bottom: 8),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text('${NumberFormat.decimalPattern('vi').format(g.min)} – ${vnd(g.max)}/${unitLabel(g.soldBy)}',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                Text(g.spec),
              ]),
              const SizedBox(height: 2),
              Text('Giá tham khảo từ ${g.sellers} nơi bán · cập nhật ${shortDate(r.searchedAt)}', style: const TextStyle(fontSize: 12.5)),
            ]),
          ),
        ),
      if (n == 0)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(children: [
            const Text('Không có món nào khớp bộ lọc'),
            const SizedBox(height: 8),
            FilledButton.tonal(onPressed: () => _set(const MarketFilter()), child: const Text('Xoá lọc')),
          ]),
        ),
      for (final m in clear) tile(m),
      if (unclear.isNotEmpty)
        Padding(
          key: const Key('market-unclear'),
          padding: const EdgeInsets.fromLTRB(0, 14, 0, 4),
          child: Text('⚠ $unclearNote', style: TextStyle(fontWeight: FontWeight.w600, color: Colors.amber.shade900)),
        ),
      for (final m in unclear) tile(m),
    ]);
  }

  static const _sourceLabels = {
    MarketSource.all: 'Tất cả',
    MarketSource.marketplace: 'Sàn TMĐT',
    MarketSource.shop: 'Tiệm',
  };
  static final _num = NumberFormat.decimalPattern('vi');

  Widget _filterBar() {
    final f = _filter;
    button(_Menu m, String label, bool on) => _MenuButton(
      key: Key('market-menu-${m.name}'),
      label: label,
      active: on,
      open: _menu == m,
      onPressed: () => setState(() => _menu = _menu == m ? null : m),
    );
    final price = switch ((f.min, f.max)) {
      (null, null) => 'Khoảng giá',
      (final a?, null) => 'Từ ${_num.format(a)}',
      (null, final b?) => 'Đến ${_num.format(b)}',
      (final a?, final b?) => '${_num.format(a)} – ${_num.format(b)}',
    };
    return Wrap(spacing: 8, runSpacing: 8, children: [
      button(_Menu.source, f.source == MarketSource.all ? 'Nguồn' : _sourceLabels[f.source]!, f.source != MarketSource.all),
      if (f.source == MarketSource.marketplace)
        button(_Menu.marketplace, 'Sàn: ${_config.marketplaces[f.marketplace] ?? 'Tất cả'}', f.marketplace != null),
      button(_Menu.price, price, f.min != null || f.max != null),
      button(_Menu.province, f.province == null ? 'Nơi bán' : '✓ ${f.province}', f.province != null),
      button(_Menu.sort, f.descending ? 'Giá giảm dần' : 'Giá tăng dần', f.descending),
    ]);
  }

  Widget _menuPanel(BuildContext context) {
    final f = _filter;
    option(String label, bool on, VoidCallback pick) => _Option(label: label, selected: on, onTap: pick);
    final Widget child = switch (_menu!) {
      _Menu.source => Column(mainAxisSize: MainAxisSize.min, children: [
        for (final e in _sourceLabels.entries) option(e.value, f.source == e.key, () => _set(f.withSource(e.key))),
      ]),
      _Menu.marketplace => Column(mainAxisSize: MainAxisSize.min, children: [
        option('Tất cả', f.marketplace == null, () => _set(f.withMarketplace(null))),
        for (final e in _config.marketplaces.entries) option(e.value, f.marketplace == e.key, () => _set(f.withMarketplace(e.key))),
      ]),
      _Menu.price => _PricePanel(min: f.min, max: f.max, onDone: (a, b) => _set(f.withPrice(a, b))),
      _Menu.province => _ProvincePanel(selected: f.province, onPick: (p) => _set(f.withProvince(p))),
      _Menu.sort => Column(mainAxisSize: MainAxisSize.min, children: [
        option('Giá tăng dần', !f.descending, () => _set(f.withDescending(false))),
        option('Giá giảm dần', f.descending, () => _set(f.withDescending(true))),
      ]),
    };
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Card(key: const Key('market-panel'), margin: const EdgeInsets.only(top: 8), clipBehavior: Clip.antiAlias, child: child),
      ),
    );
  }
}

class _MenuButton extends StatelessWidget {
  const _MenuButton({super.key, required this.label, required this.active, required this.open, required this.onPressed});
  final String label;
  final bool active;
  final bool open;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        backgroundColor: active ? scheme.secondaryContainer : null,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        minimumSize: const Size(0, 40),
        visualDensity: VisualDensity.compact,
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
        Icon(open ? Icons.arrow_drop_up : Icons.arrow_drop_down, size: 20),
      ]),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({required this.label, required this.selected, required this.onTap, this.note});
  final String label;
  final String? note;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    dense: true,
    selected: selected,
    title: Text(label),
    subtitle: note == null ? null : Text(note!),
    trailing: selected ? const Icon(Icons.check, size: 20) : null,
    onTap: onTap,
  );
}

/// Tự thêm dấu chấm hàng nghìn khi gõ.
class _ThousandsFormatter extends TextInputFormatter {
  static final _num = NumberFormat.decimalPattern('vi');

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length > 12) return oldValue;
    final text = digits.isEmpty ? '' : _num.format(int.parse(digits));
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}

class _PricePanel extends StatefulWidget {
  const _PricePanel({required this.min, required this.max, required this.onDone});
  final int? min;
  final int? max;
  final void Function(int? min, int? max) onDone;

  @override
  State<_PricePanel> createState() => _PricePanelState();
}

class _PricePanelState extends State<_PricePanel> {
  static final _num = NumberFormat.decimalPattern('vi');
  late final _from = TextEditingController(text: widget.min == null ? '' : _num.format(widget.min));
  late final _to = TextEditingController(text: widget.max == null ? '' : _num.format(widget.max));

  int? _value(TextEditingController c) => int.tryParse(c.text.replaceAll('.', ''));
  bool get _wrong => _value(_from) != null && _value(_to) != null && _value(_from)! > _value(_to)!;

  @override
  void dispose() {
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  void _done() {
    if (!_wrong) widget.onDone(_value(_from), _value(_to));
  }

  @override
  Widget build(BuildContext context) {
    field(Key key, TextEditingController c, String label, String? error) => TextField(
      key: key,
      controller: c,
      keyboardType: TextInputType.number,
      inputFormatters: [_ThousandsFormatter()],
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) => _done(),
      decoration: InputDecoration(labelText: label, suffixText: 'đ', errorText: error, errorMaxLines: 2, isDense: true),
    );
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: field(const Key('market-from'), _from, 'Từ', _wrong ? 'Từ đang lớn hơn Đến' : null)),
          const SizedBox(width: 8),
          Expanded(child: field(const Key('market-to'), _to, 'Đến', null)),
        ]),
        const SizedBox(height: 8),
        FilledButton(key: const Key('market-price-done'), onPressed: _wrong ? null : _done, child: const Text('Xong')),
      ]),
    );
  }
}

class _ProvincePanel extends StatefulWidget {
  const _ProvincePanel({required this.selected, required this.onPick});
  final String? selected;
  final ValueChanged<String?> onPick;

  @override
  State<_ProvincePanel> createState() => _ProvincePanelState();
}

class _ProvincePanelState extends State<_ProvincePanel> {
  String _q = '';

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
    Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: TextField(
        key: const Key('market-province-q'),
        onChanged: (v) => setState(() => _q = v),
        decoration: const InputDecoration(hintText: 'Tìm tỉnh, thành phố', isDense: true, prefixIcon: Icon(Icons.search)),
      ),
    ),
    ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 260),
      child: ListView(shrinkWrap: true, children: [
        if (_q.trim().isEmpty) _Option(label: 'Tất cả', selected: widget.selected == null, onTap: () => widget.onPick(null)),
        for (final p in searchProvinces(_q))
          _Option(label: p, note: p == kMyProvince ? 'nơi của bạn' : null, selected: widget.selected == p, onTap: () => widget.onPick(p)),
      ]),
    ),
  ]);
}

class _ItemTile extends StatelessWidget {
  const _ItemTile({required this.item, required this.onTap, required this.onSave});
  final MarketItem item;
  final VoidCallback onTap;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final m = item;
    final scheme = Theme.of(context).colorScheme;
    final sub = [?perM2Text(m), if (m.seller.isNotEmpty) m.seller].join(' · ');
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('market-item-${m.id}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(width: 60, height: 60, child: MarketImage(m.imageUrl)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(m.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(vnd(m.priceVnd), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: scheme.outline)),
              ]),
            ),
            const SizedBox(width: 6),
            OutlinedButton(
              key: Key('market-save-${m.id}'),
              onPressed: onSave,
              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10), minimumSize: const Size(0, 38)),
              child: const Text('+ Lưu'),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.surfaceContainerHighest;
    box(double? w, double h) => Container(width: w, height: h, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(8)));
    return Shimmer(
      key: const Key('market-loading'),
      child: ListView(padding: const EdgeInsets.all(12), physics: const NeverScrollableScrollPhysics(), children: [
        for (var i = 0; i < 6; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(children: [
              box(60, 60),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  box(null, 14),
                  const SizedBox(height: 8),
                  box(120, 14),
                ]),
              ),
            ]),
          ),
      ]),
    );
  }
}
