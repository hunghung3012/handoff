import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/maps/maps.dart';
import '../../../core/result/result.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../catalog/presentation/my_materials_screen.dart';
import '../../projects/data/projects_repository.dart';
import '../../projects/domain/project.dart';
import '../data/saved_shops_repository.dart';
import '../data/shops_repository.dart';
import '../domain/shop.dart';

/// Tâm tìm cửa hàng: GPS máy, địa chỉ 1 dự án, điểm chọn trên bản đồ, hoặc tâm mặc định khi không có gì.
enum ShopCenterKind { gps, project, map, fallback }

class ShopCenter {
  const ShopCenter(this.point, this.label, this.kind);
  final GeoPoint point;
  final String label;
  final ShopCenterKind kind;
}

/// Tab Cửa hàng (C7, chỉ thợ): tìm cửa hàng vật tư quanh vị trí hiện tại. Mặc định tick các từ khoá `default` trong file
/// (data/shop-search/keywords.json), tick thêm / bỏ tick hoặc gõ thêm. Gateway gọi Serper (Google Maps), tự tính km, sắp gần → xa.
class ShopsScreen extends StatefulWidget {
  const ShopsScreen({
    super.key,
    this.repo,
    this.saved,
    this.catalog,
    this.projects,
    this.location,
    this.mapConfig,
    this.now,
  });
  final ShopsRepository? repo;
  final SavedShopsRepository? saved;
  final CatalogRepository? catalog;
  final ProjectsRepository? projects;
  final LocationService? location;
  final MapConfig? mapConfig;

  /// Giờ hiện tại (test truyền cố định) để chọn dòng giờ mở cửa hôm nay.
  final DateTime Function()? now;

  @override
  State<ShopsScreen> createState() => _ShopsScreenState();
}

class _ShopsScreenState extends State<ShopsScreen> {
  late final _repo = widget.repo ?? getIt<ShopsRepository>();
  late final _projectsRepo = widget.projects ?? getIt<ProjectsRepository>();
  late final _savedRepo = widget.saved ?? getIt<SavedShopsRepository>();
  late final _catalog = widget.catalog ?? getIt<CatalogRepository>();
  late final _loc = widget.location ?? getIt<LocationService>();
  late final _mapConfig = widget.mapConfig ?? getIt<MapConfig>();
  final _extraCtrl = TextEditingController();

  List<ShopKeyword>? _keywords;
  final _selected = <String>{};
  final _extra = <String>[];
  List<Project> _placedProjects = const [];

  ShopCenter? _center;
  String? _centerNote;
  bool _locating = false;

  ShopSearchResult? _result;
  bool _searching = false;
  String? _error;
  ShopSort _sort = ShopSort.nearest;

  /// Đang xem "Tìm quanh đây" (false) hay "Đã lưu" (true).
  bool _showSaved = false;
  List<SavedShop>? _saved;
  String? _savedError;

  /// placeKey → đại lý đã lưu (tô biểu tượng lưu trên thẻ kết quả tìm).
  Map<String, SavedShop> get _savedByKey => {
    for (final s in _saved ?? const <SavedShop>[]) s.shop.id: s,
  };

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _extraCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSaved() async {
    final r = await _savedRepo.list();
    if (!mounted) return;
    setState(
      () => r.when(
        ok: (v) {
          _saved = v;
          _savedError = null;
        },
        err: (e) => _savedError = e.message,
      ),
    );
  }

  Future<void> _toggleSave(Shop shop) async {
    final old = _savedByKey[shop.id];
    if (old != null) return _unsave(old);
    final r = await _savedRepo.save(shop);
    if (!mounted) return;
    r.when(
      ok: (s) {
        setState(() => _saved = [s, ...?_saved?.where((x) => x.id != s.id)]);
        context.toast('Đã lưu "${shop.name}" vào Đại lý đã lưu');
      },
      err: (e) => context.toast(e.message),
    );
  }

  Future<void> _unsave(SavedShop s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Bỏ lưu đại lý?'),
        content: Text(
          'Xoá "${s.shop.name}" khỏi Đại lý đã lưu. Vật liệu đã ghi tên tiệm này vẫn giữ nguyên.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Huỷ'),
          ),
          FilledButton(
            key: const Key('unsave-ok'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Bỏ lưu'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final r = await _savedRepo.remove(s.id);
    if (!mounted) return;
    r.when(
      ok: (_) =>
          setState(() => _saved = _saved?.where((x) => x.id != s.id).toList()),
      err: (e) => context.toast(e.message),
    );
  }

  Future<void> _editNote(SavedShop s) async {
    final ctrl = TextEditingController(text: s.note);
    final note = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Ghi chú: ${s.shop.name}'),
        content: TextField(
          key: const Key('saved-note'),
          controller: ctrl,
          maxLength: 500,
          decoration: const InputDecoration(
            hintText: 'vd. anh Hùng, chiết khấu 5%, giao trong ngày',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Huỷ'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (note == null || !mounted) return;
    final r = await _savedRepo.updateNote(s.id, note);
    if (!mounted) return;
    r.when(
      ok: (u) => setState(
        () => _saved = [
          for (final x in _saved ?? const <SavedShop>[]) x.id == u.id ? u : x,
        ],
      ),
      err: (e) => context.toast(e.message),
    );
  }

  /// Mở form thêm vật liệu, điền sẵn tiệm (nhà cung cấp), SĐT + địa chỉ (ghi chú), nhóm theo từ khoá tìm ra tiệm.
  Future<void> _addMaterial(Shop shop) async {
    final cats = await _catalog.categories();
    if (!mounted) return;
    final labels = shop.matched.toSet();
    final hint = (_keywords ?? const <ShopKeyword>[])
        .where((k) => labels.contains(k.label) && k.categoryId != null)
        .map((k) => k.categoryId)
        .firstOrNull;
    switch (cats) {
      case Err(:final error):
        context.toast('Không tải được nhóm vật liệu: ${error.message}');
      case Ok(value: final list):
        final saved = await showDialog<bool>(
          context: context,
          builder: (_) => MaterialFormDialog(
            repo: _catalog,
            categories: list,
            initialSupplier: shop.name,
            initialNote: shop.contactNote,
            initialCategoryId: hint,
            savedShops: _savedRepo,
          ),
        );
        if (saved == true && mounted) {
          context.toast('Đã thêm vào Vật liệu của tôi (nhà cung cấp: ${shop.name})');
        }
    }
  }

  Future<void> _start() async {
    unawaited(_loadSaved());
    final (kw, pj) = await (_repo.keywords(), _projectsRepo.list()).wait;
    if (!mounted) return;
    setState(() {
      kw.when(
        ok: (items) {
          _keywords = items;
          _selected.addAll(ShopKeyword.defaultIds(items));
        },
        err: (e) => _error = 'Không tải được danh sách từ khoá: ${e.message}',
      );
      _placedProjects = pj.when(
        ok: (ps) => [
          for (final p in ps)
            if (p.location != null) p,
        ],
        err: (_) => const [],
      );
    });
    await _useGps(fallback: true);
    if (mounted && _keywords != null) await _search();
  }

  /// Lấy GPS. [fallback]: lần đầu mở tab mà GPS lỗi (từ chối quyền, máy bàn) → dùng dự án có toạ độ, không thì tâm
  /// mặc định, kèm ghi chú vì sao, để màn không bị trống.
  Future<void> _useGps({bool fallback = false}) async {
    setState(() {
      _locating = true;
      _centerNote = null;
    });
    try {
      final p = await _loc.current();
      if (!mounted) return;
      setState(
        () => _center = ShopCenter(p, 'Vị trí hiện tại', ShopCenterKind.gps),
      );
    } on LocationFailure catch (e) {
      if (!mounted) return;
      setState(() {
        if (fallback || _center == null) {
          final p = _placedProjects.isEmpty ? null : _placedProjects.first;
          _center = p != null
              ? ShopCenter(
                  p.location!.point,
                  'Dự án: ${p.name}',
                  ShopCenterKind.project,
                )
              : ShopCenter(
                  _mapConfig.defaultCenter,
                  'Tâm mặc định (Hà Nội)',
                  ShopCenterKind.fallback,
                );
          // Chỉ lấy câu đầu: câu sau của LocationFailure hướng dẫn kéo bản đồ (dành cho màn chọn vị trí).
          _centerNote =
              '${e.message.split('.').first}. Đang tìm quanh ${p != null ? 'dự án "${p.name}"' : 'tâm mặc định'}, '
              'bấm "Đổi" để chọn điểm khác.';
        } else {
          _centerNote = e.message;
        }
      });
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _pickOnMap() async {
    final c = _center;
    final picked = await pickLocation(
      context,
      title: 'Chọn điểm tìm cửa hàng',
      initial: c == null ? null : Place(point: c.point, addressText: c.label),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _center = ShopCenter(
        picked.point,
        picked.addressText,
        ShopCenterKind.map,
      );
      _centerNote = null;
    });
    await _search();
  }

  Future<void> _changeCenter(String choice) async {
    if (choice == 'gps') {
      await _useGps();
      await _search();
    } else if (choice == 'map') {
      await _pickOnMap();
    } else {
      final p = _placedProjects.firstWhere((x) => x.id == choice);
      setState(() {
        _center = ShopCenter(
          p.location!.point,
          'Dự án: ${p.name}',
          ShopCenterKind.project,
        );
        _centerNote = null;
      });
      await _search();
    }
  }

  void _addExtra() {
    final t = _extraCtrl.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (t.length < 2) return context.toast('Từ khoá cần ít nhất 2 ký tự');
    if (_extra.length >= 5) return context.toast('Tối đa 5 từ khoá tự gõ');
    if (_extra.any((x) => x.toLowerCase() == t.toLowerCase())) {
      return _extraCtrl.clear();
    }
    setState(() => _extra.add(t));
    _extraCtrl.clear();
  }

  Future<void> _search() async {
    final c = _center;
    if (c == null || _searching) return;
    if (_selected.isEmpty && _extra.isEmpty) {
      setState(() => _error = 'Chọn hoặc gõ ít nhất 1 từ khoá');
      return;
    }
    setState(() {
      _searching = true;
      _error = null;
    });
    final ids = [
      for (final k in _keywords ?? const <ShopKeyword>[])
        if (_selected.contains(k.id)) k.id,
    ];
    final r = await _repo.search(c.point, keywordIds: ids, extra: _extra);
    if (!mounted) return;
    setState(() {
      _searching = false;
      switch (r) {
        case Ok(:final value):
          _result = value;
        case Err(:final error):
          _error = error.message;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final pad = UIConst.horizontalPadding.w;
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(pad, 12.h, pad, 0),
              sliver: SliverList.list(
                children: [
                  const AppText(
                    'Cửa hàng vật tư',
                    textColor: Color(0xFF1E293B),
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    textAlign: TextAlign.left,
                  ),
                  SizedBox(height: 8.h),
                  SegmentedButton<bool>(
                    key: const Key('shops-view'),
                    showSelectedIcon: false,
                    segments: [
                      const ButtonSegment(
                        value: false,
                        icon: Icon(Icons.travel_explore),
                        label: Text('Tìm quanh đây'),
                      ),
                      ButtonSegment(
                        value: true,
                        icon: const Icon(Icons.bookmark),
                        label: Text('Đã lưu (${_saved?.length ?? 0})'),
                      ),
                    ],
                    selected: {_showSaved},
                    onSelectionChanged: (v) =>
                        setState(() => _showSaved = v.first),
                  ),
                  SizedBox(height: 8.h),
                  if (_showSaved)
                    ..._savedHeader()
                  else ...[
                    _centerRow(),
                    if (_centerNote != null)
                      Padding(
                        padding: EdgeInsets.only(top: 4.h),
                        child: Text(
                          _centerNote!,
                          style: TextStyle(
                            fontSize: 12.sp,
                            color: Colors.orange.shade800,
                          ),
                        ),
                      ),
                    SizedBox(height: 12.h),
                    _keywordsSection(),
                    SizedBox(height: 8.h),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            key: const Key('shops-search'),
                            onPressed: _searching || _center == null
                                ? null
                                : _search,
                            icon: _searching
                                ? const SizedBox.square(
                                    dimension: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.search),
                            label: Text(
                              'Tìm (${_selected.length + _extra.length} từ khoá)',
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 12.h),
                    if (_error != null)
                      Padding(
                        padding: EdgeInsets.only(bottom: 8.h),
                        child: Text(
                          _error!,
                          key: const Key('shops-error'),
                          style: const TextStyle(color: Colors.red),
                        ),
                      ),
                    if (_result != null) _resultHeader(_result!),
                  ],
                ],
              ),
            ),
            if (_showSaved)
              _savedList()
            else if (_result != null)
              _resultList(_result!),
            SliverToBoxAdapter(child: SizedBox(height: 24.h)),
          ],
        ),
      ),
    );
  }

  Widget _centerRow() {
    final c = _center;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
      decoration: BoxDecoration(
        color: ColorName.grayF3,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            c?.kind == ShopCenterKind.gps ? Icons.my_location : Icons.place,
            color: ColorName.primary,
            size: 20,
          ),
          SizedBox(width: 8.w),
          Expanded(
            child: _locating
                ? const Text('Đang lấy vị trí hiện tại…')
                : Text(
                    c == null ? 'Chưa có vị trí' : 'Tìm quanh: ${c.label}',
                    key: const Key('shops-center'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
          ),
          PopupMenuButton<String>(
            key: const Key('shops-center-menu'),
            tooltip: 'Đổi điểm tìm',
            onSelected: _changeCenter,
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'gps',
                child: ListTile(
                  leading: Icon(Icons.my_location),
                  title: Text('Vị trí hiện tại (GPS)'),
                ),
              ),
              for (final p in _placedProjects)
                PopupMenuItem(
                  value: p.id,
                  child: ListTile(
                    leading: const Icon(Icons.work_outline),
                    title: Text(p.name),
                    subtitle: Text(
                      p.location!.addressText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              const PopupMenuItem(
                value: 'map',
                child: ListTile(
                  leading: Icon(Icons.map_outlined),
                  title: Text('Chọn trên bản đồ…'),
                ),
              ),
            ],
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Text(
                'Đổi',
                style: TextStyle(
                  color: ColorName.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _keywordsSection() {
    final kws = _keywords;
    final allOn = kws != null && kws.every((k) => _selected.contains(k.id));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Từ khoá',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            if (kws != null)
              TextButton(
                onPressed: () => setState(
                  () => allOn
                      ? _selected.clear()
                      : _selected.addAll(kws.map((k) => k.id)),
                ),
                child: Text(allOn ? 'Bỏ chọn hết' : 'Chọn hết'),
              ),
          ],
        ),
        if (kws == null && _error == null) const LinearProgressIndicator(),
        Wrap(
          spacing: 6.w,
          runSpacing: 4.h,
          children: [
            for (final k in kws ?? const <ShopKeyword>[])
              FilterChip(
                key: Key('kw-${k.id}'),
                label: Text(k.label),
                selected: _selected.contains(k.id),
                onSelected: (on) => setState(
                  () => on ? _selected.add(k.id) : _selected.remove(k.id),
                ),
              ),
            for (final x in _extra)
              InputChip(
                label: Text(x),
                selected: true,
                onDeleted: () => setState(() => _extra.remove(x)),
              ),
          ],
        ),
        SizedBox(height: 8.h),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('shops-extra'),
                controller: _extraCtrl,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _addExtra(),
                decoration: const InputDecoration(
                  isDense: true,
                  hintText: 'Gõ thêm từ khoá, vd. "gạch men Đồng Tâm"',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Thêm từ khoá',
              onPressed: _addExtra,
              icon: const Icon(Icons.add_circle, color: ColorName.primary),
            ),
          ],
        ),
      ],
    );
  }

  Widget _resultHeader(ShopSearchResult r) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (r.failed.isNotEmpty)
        Padding(
          padding: EdgeInsets.only(bottom: 8.h),
          child: Text(
            'Không tìm được: ${r.failed.expand((f) => f.labels).join(', ')} (${r.failed.first.message})',
            style: TextStyle(fontSize: 12.sp, color: Colors.orange.shade800),
          ),
        ),
      Row(
        children: [
          Expanded(
            child: Text(
              '${r.items.length} cửa hàng${r.radiusKm == null ? '' : ' trong ${_fmtKm(r.radiusKm!)} km'}',
              key: const Key('shops-count'),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          SegmentedButton<ShopSort>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: ShopSort.nearest, label: Text('Gần nhất')),
              ButtonSegment(
                value: ShopSort.topRated,
                label: Text('Đánh giá cao'),
              ),
            ],
            selected: {_sort},
            onSelectionChanged: (s) => setState(() => _sort = s.first),
          ),
        ],
      ),
      if (r.truncated > 0)
        Padding(
          padding: EdgeInsets.only(top: 4.h),
          child: Text(
            'Chỉ hiện ${r.items.length} tiệm gần nhất, ẩn ${r.truncated} tiệm xa hơn.',
            style: TextStyle(fontSize: 12.sp, color: ColorName.gray77),
          ),
        ),
      SizedBox(height: 8.h),
      if (r.items.isEmpty)
        const Text(
          'Không có cửa hàng nào quanh điểm này. Thử đổi điểm hoặc thêm từ khoá.',
        ),
    ],
  );

  static String _fmtKm(double km) => km == km.roundToDouble()
      ? '${km.round()}'
      : km.toStringAsFixed(1).replaceAll('.', ',');

  Widget _resultList(ShopSearchResult r) {
    final items = sortShops(r.items, _sort);
    final now = (widget.now ?? DateTime.now)();
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: UIConst.horizontalPadding.w),
      sliver: SliverList.builder(
        itemCount: items.length,
        itemBuilder: (_, i) => ShopCard(
          shop: items[i],
          now: now,
          saved: _savedByKey.containsKey(items[i].id),
          onToggleSave: () => _toggleSave(items[i]),
          onAddMaterial: () => _addMaterial(items[i]),
        ),
      ),
    );
  }

  List<Widget> _savedHeader() => [
    if (_savedError != null)
      Text(_savedError!, style: const TextStyle(color: Colors.red)),
    if (_saved == null && _savedError == null) const LinearProgressIndicator(),
    if (_saved != null && _saved!.isEmpty)
      const Padding(
        padding: EdgeInsets.only(top: 24),
        child: Text(
          'Chưa lưu đại lý nào. Ở "Tìm quanh đây", bấm biểu tượng lưu trên thẻ cửa hàng quen.',
        ),
      ),
    if (_saved != null && _saved!.isNotEmpty)
      Padding(
        padding: EdgeInsets.only(bottom: 8.h),
        child: Text(
          'Gọi, chỉ đường, nhập vật liệu từ tiệm quen mà không cần tìm lại.',
          style: TextStyle(fontSize: 12.sp, color: ColorName.gray77),
        ),
      ),
  ];

  Widget _savedList() {
    final now = (widget.now ?? DateTime.now)();
    final items = _saved ?? const <SavedShop>[];
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: UIConst.horizontalPadding.w),
      sliver: SliverList.builder(
        itemCount: items.length,
        itemBuilder: (_, i) => ShopCard(
          shop: items[i].shop,
          now: now,
          saved: true,
          note: items[i].note,
          onToggleSave: () => _unsave(items[i]),
          onAddMaterial: () => _addMaterial(items[i].shop),
          onEditNote: () => _editNote(items[i]),
        ),
      ),
    );
  }
}

/// Thẻ 1 cửa hàng. Trường nào Google không có thì ẩn (không SĐT → tắt nút Gọi, không giờ → ẩn dòng giờ).
class ShopCard extends StatelessWidget {
  const ShopCard({
    super.key,
    required this.shop,
    required this.now,
    this.saved = false,
    this.note,
    this.onToggleSave,
    this.onAddMaterial,
    this.onEditNote,
  });
  final Shop shop;
  final DateTime now;

  /// Đã có trong "Đại lý đã lưu" (biểu tượng lưu tô đậm, bấm = bỏ lưu).
  final bool saved;

  /// Ghi chú riêng của thợ (chỉ đại lý đã lưu).
  final String? note;
  final VoidCallback? onToggleSave;
  final VoidCallback? onAddMaterial;
  final VoidCallback? onEditNote;

  static String _km(double km) => km < 1
      ? '${(km * 1000).round()} m'
      : '${km.toStringAsFixed(1).replaceAll('.', ',')} km';

  @override
  Widget build(BuildContext context) {
    final hours = shop.hoursOn(now);
    final grey = TextStyle(fontSize: 13.sp, color: ColorName.gray55);
    return Card(
      key: Key('shop-${shop.id}'),
      margin: EdgeInsets.only(bottom: 10.h),
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: ColorName.grayE8),
      ),
      elevation: 0,
      child: Padding(
        padding: EdgeInsets.all(12.r),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    shop.name,
                    style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                SizedBox(width: 8.w),
                if (shop.distanceKm != null)
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 8.w,
                      vertical: 2.h,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE0ECFF),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      _km(shop.distanceKm!),
                      style: const TextStyle(
                        color: ColorName.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                if (onToggleSave != null)
                  IconButton(
                    key: Key('save-${shop.id}'),
                    tooltip: saved ? 'Bỏ lưu đại lý' : 'Lưu đại lý',
                    visualDensity: VisualDensity.compact,
                    onPressed: onToggleSave,
                    icon: Icon(
                      saved ? Icons.bookmark : Icons.bookmark_border,
                      color: saved ? ColorName.primary : ColorName.gray77,
                    ),
                  ),
              ],
            ),
            SizedBox(height: 4.h),
            Row(
              children: [
                if (shop.rating != null) ...[
                  const Icon(Icons.star, size: 16, color: Color(0xFFF59E0B)),
                  Text(
                    ' ${shop.rating!.toStringAsFixed(1).replaceAll('.', ',')}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(' (${shop.ratingCount} đánh giá)', style: grey),
                ] else
                  Text('Chưa có đánh giá', style: grey),
                if (shop.category != null)
                  Expanded(
                    child: Text(
                      '  ·  ${shop.category}',
                      style: grey,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
            ),
            if (shop.address.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(top: 4.h),
                child: Text(shop.address, style: grey),
              ),
            if (hours != null)
              Padding(
                padding: EdgeInsets.only(top: 2.h),
                child: Text('Hôm nay: $hours', style: grey),
              ),
            if (note != null)
              Padding(
                padding: EdgeInsets.only(top: 4.h),
                child: Text(
                  'Ghi chú: $note',
                  key: Key('note-${shop.id}'),
                  style: TextStyle(
                    fontSize: 13.sp,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
            if (shop.matched.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(top: 4.h),
                child: Text(
                  'Khớp: ${shop.matched.join(', ')}',
                  style: TextStyle(fontSize: 12.sp, color: ColorName.gray99),
                ),
              ),
            SizedBox(height: 8.h),
            Wrap(
              spacing: 8.w,
              runSpacing: 6.h,
              children: [
                OutlinedButton.icon(
                  key: Key('call-${shop.id}'),
                  onPressed: shop.phone == null
                      ? null
                      : () => launchUrl(
                          Uri(
                            scheme: 'tel',
                            path: shop.phone!.replaceAll(' ', ''),
                          ),
                        ),
                  icon: const Icon(Icons.call, size: 18),
                  label: Text(shop.phone ?? 'Không có SĐT'),
                ),
                FilledButton.icon(
                  key: Key('directions-${shop.id}'),
                  onPressed: () => launchUrl(
                    shop.mapsUri,
                    mode: LaunchMode.externalApplication,
                  ),
                  icon: const Icon(Icons.directions, size: 18),
                  label: const Text('Chỉ đường'),
                ),
                if (onAddMaterial != null)
                  TextButton.icon(
                    key: Key('add-material-${shop.id}'),
                    onPressed: onAddMaterial,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Nhập vật liệu'),
                  ),
                if (onEditNote != null)
                  TextButton.icon(
                    key: Key('edit-note-${shop.id}'),
                    onPressed: onEditNote,
                    icon: const Icon(Icons.edit_note, size: 18),
                    label: const Text('Ghi chú'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
