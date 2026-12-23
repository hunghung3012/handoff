import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:pull_down_button/pull_down_button.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../catalog/data/catalog_repository.dart';
import '../data/estimates_repository.dart';
import 'work_labels.dart';
import 'work_detail_sheet.dart' show PriceBadge;

/// Mức giá của estimator (D2): thấp / trung vị / cao.
const tierLabel = {'min': 'Thấp', 'median': 'Trung bình', 'max': 'Cao'};

/// Màn hạng mục dự toán (chép bố cục estimate_detail_page của app cũ, ảnh "Dự án sơn phòng ngủ"):
/// tên + vị trí, nhóm mở/gập (mỗi nhóm = 1 hạng mục khu vực · bề mặt · công việc) với dòng vật liệu / nhân công / máy,
/// chân trang chi phí chung, lợi nhuận, VAT, tổng; nút "Chuyển thành ▾" → Báo giá.
/// Dự toán đã lưu không sửa được (sửa = lập dự toán mới); mọi số do estimator tính, màn chỉ hiển thị.
class EstimateDetailScreen extends StatefulWidget {
  const EstimateDetailScreen({super.key, required this.estimate, this.location, this.onConvertToQuote, this.catalog});

  final Json estimate;
  final String? location;

  /// null = không cho chuyển (đã ký hợp đồng / khách xem).
  final Future<void> Function(Json estimate, String tier)? onConvertToQuote;
  final CatalogRepository? catalog;

  @override
  State<EstimateDetailScreen> createState() => _EstimateDetailScreenState();
}

class _EstimateDetailScreenState extends State<EstimateDetailScreen> {
  final Set<int> _expanded = {};
  String _tier = 'median';
  bool _converting = false;

  /// Tên nhóm vật liệu theo resourceId (khi chưa chọn sản phẩm cụ thể).
  Map<String, String> _resourceNames = const {};

  @override
  void initState() {
    super.initState();
    final repo = widget.catalog ?? (getIt.isRegistered<CatalogRepository>() ? getIt<CatalogRepository>() : null);
    repo?.categories().then((r) {
      if (!mounted) return;
      r.when(
        ok: (v) => setState(
          () => _resourceNames = {
            for (final c in v)
              if (c.resourceId != null) c.resourceId!: c.name,
          },
        ),
        err: (_) {},
      );
    });
  }

  Json get _result => widget.estimate['result'] as Json;
  List<Json> get _lines => [for (final l in (_result['lines'] as List? ?? const [])) l as Json];

  num _m(Object? money) => ((money as Json?)?[_tier] as num?) ?? 0;
  String _vnd(num v) => 'VND ${v.toDouble().formattedPrice}';

  static const _kindLabel = {
    'labor': 'Nhân công',
    'machine': 'Máy thi công',
    'other_material': 'Vật liệu khác',
    'other_machine': 'Máy khác',
    'material': 'Vật liệu',
  };

  String _resourceName(Json r) =>
      ((r['material'] as Json?)?['name'] as String?) ??
      r['name'] as String? ??
      _resourceNames[r['id']] ??
      _kindLabel[r['kind']] ??
      '${r['id']}';

  Future<void> _convert() async {
    setState(() => _converting = true);
    await widget.onConvertToQuote!(widget.estimate, _tier);
    if (mounted) setState(() => _converting = false);
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.estimate;
    final name = (e['name'] as String?) ?? 'Dự toán ${DateTime.tryParse('${e['createdAt']}').localized}';
    final lines = _lines;
    final warnings = [for (final w in (_result['warnings'] as List? ?? const [])) '$w'];
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppPageHeader(
        border: false,
        titleWidget: const SizedBox(),
        actions: [
          if (widget.onConvertToQuote != null)
            PullDownButton(
              itemBuilder: (_) => [
                PullDownMenuItem(
                  onTap: _convert,
                  title: 'Báo giá (mức ${tierLabel[_tier]!.toLowerCase()})',
                  iconWidget: Assets.icons.icProposal.svg(width: 20.w),
                ),
              ],
              buttonBuilder: (_, showMenu) => AppButton(
                key: const Key('convert-to'),
                width: 130,
                height: 35,
                title: 'Chuyển thành',
                isLoading: _converting,
                onPressed: showMenu,
                prefixIcon: const Icon(Icons.keyboard_arrow_down, color: Colors.white),
              ),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: UIConst.horizontalPadding.w,
                        vertical: UIConst.verticalPadding.h,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AppText(
                            name,
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                            textColor: ColorName.black07,
                            textAlign: TextAlign.left,
                            maxLines: 2,
                          ),
                          SizedBox(height: 4.h),
                          AppText(
                            [
                              ?widget.location,
                              'Đơn giá ${_result['region'] ?? ''} ${_result['period'] ?? ''}'.trim(),
                            ].join(' · '),
                            fontSize: 13,
                            textColor: ColorName.gray55,
                            textAlign: TextAlign.left,
                            maxLines: 2,
                          ),
                          for (final w in warnings)
                            AppText(
                              '⚠ $w',
                              fontSize: 12,
                              textColor: Colors.orange.shade800,
                              textAlign: TextAlign.left,
                              maxLines: null,
                              padding: EdgeInsets.only(top: 6.h),
                            ),
                          SizedBox(height: 12.h),
                          const Divider(color: ColorName.whiteEE, height: 1),
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: 20.w),
                    sliver: SliverList.builder(
                      itemCount: lines.length,
                      itemBuilder: (_, i) => _CategoryCard(
                        key: Key('category-$i'),
                        title: workTitle(
                          lines[i]['room'],
                          lines[i]['surface'],
                          lines[i]['label'] ?? lines[i]['normName'],
                        ),
                        subtitle: '${lines[i]['quantity']} ${unitLabel(lines[i]['unit'])}',
                        total: _vnd(_m(lines[i]['directCost'])),
                        expanded: _expanded.contains(i),
                        onTap: () => setState(() => _expanded.contains(i) ? _expanded.remove(i) : _expanded.add(i)),
                        items: [
                          for (final r in (lines[i]['resources'] as List? ?? const []).cast<Json>())
                            _ItemCard(
                              name: _resourceName(r),
                              resource: r,
                              detail: '${r['quantity']} ${unitLabel(r['unit'])} x ${_vnd(_m(r['unitPrice']))}',
                              total: _vnd(_m(r['cost'])),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            _Footer(
              markup: (e['markup'] as Json?) ?? const {},
              totals: (_result['totals'] as Json?) ?? const {},
              tier: _tier,
              onTier: (t) => setState(() => _tier = t),
            ),
          ],
        ),
      ),
    );
  }
}

/// Nhóm hạng mục mở / gập (app cũ: CategoryCard).
class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.total,
    required this.expanded,
    required this.onTap,
    required this.items,
  });

  final String title;
  final String subtitle;
  final String total;
  final bool expanded;
  final VoidCallback onTap;
  final List<Widget> items;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8.r),
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 14.h),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppText(
                      title,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      textColor: ColorName.black07,
                      textAlign: TextAlign.left,
                      maxLines: 5,
                    ),
                    SizedBox(height: 2.h),
                    AppText(subtitle, fontSize: 12, textColor: ColorName.gray55, textAlign: TextAlign.left),
                  ],
                ),
              ),
              SizedBox(width: 6.w),
              SizedBox(
                width: 120.w,
                child: AppText(
                  total,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  textColor: ColorName.black07,
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  enableAutoResize: true,
                ),
              ),
              SizedBox(width: 8.w),
              AnimatedRotation(
                turns: expanded ? 0 : -0.25,
                duration: const Duration(milliseconds: 200),
                child: Icon(Icons.expand_more_rounded, size: 20.sp, color: ColorName.gray55),
              ),
            ],
          ),
        ),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeInOut,
        child: expanded
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ...items,
                  SizedBox(height: 4.h),
                ],
              )
            : const SizedBox.shrink(),
      ),
      const Divider(color: ColorName.whiteEE, height: 1),
    ],
  );
}

/// Dòng vật liệu / nhân công trong nhóm (app cũ: ItemCard, nền xám nhạt).
class _ItemCard extends StatelessWidget {
  const _ItemCard({required this.name, required this.detail, required this.total, required this.resource});
  final Json resource;
  final String name;
  final String detail;
  final String total;

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(color: ColorName.whiteEE),
    margin: EdgeInsets.only(bottom: 2.h),
    padding: EdgeInsets.symmetric(vertical: 8.h, horizontal: 12.w),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppText(
                name,
                fontSize: 14,
                fontWeight: FontWeight.w500,
                textColor: ColorName.black07,
                textAlign: TextAlign.left,
                maxLines: 2,
              ),
              SizedBox(height: 2.h),
              AppText(detail, fontSize: 12, textColor: ColorName.gray55, textAlign: TextAlign.left),
              if (resource['priceBasis'] != null) PriceBadge(resource['priceBasis'], city: resource['borrowedFrom']),
              if (resource['priceNote'] != null) Text(resource['priceNote']),
            ],
          ),
        ),
        SizedBox(width: 8.w),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 130.w),
          child: AppText(
            total,
            fontSize: 14,
            fontWeight: FontWeight.w500,
            textColor: ColorName.black07,
            textAlign: TextAlign.right,
            maxLines: 1,
            enableAutoResize: true,
          ),
        ),
      ],
    ),
  );
}

/// Chân trang tổng (app cũ: Markup / Tax / Total). Phần trăm là của dự toán đã lưu (không sửa ở đây);
/// số tiền do estimator tính, chọn theo mức giá.
class _Footer extends StatelessWidget {
  const _Footer({required this.markup, required this.totals, required this.tier, required this.onTier});

  final Json markup;
  final Json totals;
  final String tier;
  final ValueChanged<String> onTier;

  String _v(String k) => 'VND ${(((totals[k] as Json?)?[tier] as num?) ?? 0).toDouble().formattedPrice}';

  Widget _row(String label, String value) => Padding(
    padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
    child: Row(
      children: [
        Flexible(child: AppText(label, fontSize: 14, textColor: ColorName.gray55, maxLines: 1, enableAutoResize: true)),
        SizedBox(width: 12.w),
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: AppText(
              value,
              maxLines: 1,
              enableAutoResize: true,
              fontSize: 14,
              fontWeight: FontWeight.w500,
              textColor: ColorName.black07,
              textAlign: TextAlign.right,
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.fromLTRB(0, 4.h, 16.w, 20.h),
    decoration: BoxDecoration(
      color: Colors.white,
      border: const Border(top: BorderSide(color: ColorName.whiteEE)),
      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 8, offset: const Offset(0, -2))],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(12.w, 6.h, 0, 2.h),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 6,
            children: [
              const AppText('Mức giá:', fontSize: 14, textColor: ColorName.gray55),
              SizedBox(width: 8.w),
              for (final t in tierLabel.keys)
                Padding(
                  padding: EdgeInsets.only(right: 6.w),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque, // AppText bỏ qua chạm (IgnorePointer)
                    key: Key('tier-$t'),
                    onTap: () => onTier(t),
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.h),
                      decoration: BoxDecoration(
                        color: t == tier ? ColorName.primary.withValues(alpha: 0.12) : Colors.transparent,
                        borderRadius: BorderRadius.circular(20.r),
                        border: Border.all(color: t == tier ? ColorName.primary : ColorName.grayCC),
                      ),
                      child: AppText(
                        tierLabel[t],
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        textColor: t == tier ? ColorName.primary : ColorName.gray77,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        _row('Trực tiếp :', _v('direct')),
        _row('Chi phí chung (${markup['overheadPct'] ?? 0}%) :', _v('overhead')),
        _row('Lợi nhuận (${markup['profitPct'] ?? 0}%) :', _v('profit')),
        _row('VAT (${markup['vatPct'] ?? 0}%) :', _v('vat')),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 12.w),
          child: const Divider(color: ColorName.whiteEE, height: 1),
        ),
        SizedBox(height: 12.h),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 12.w),
          child: Row(
            children: [
              const AppText('Tổng', fontSize: 17, fontWeight: FontWeight.w700, textAlign: TextAlign.left),
              SizedBox(width: 12.w),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: AppText(
                    _v('total'),
                    key: const Key('estimate-total'),
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    enableAutoResize: true,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
