import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:pull_down_button/pull_down_button.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../data/quotes_repository.dart';
import 'quote_widgets.dart';
import 'quotes_tab.dart' show openQuote;

/// Tab Báo giá ở thanh dưới (app cũ: tab Proposals): mọi báo giá của mọi dự án, lọc theo trạng thái.
/// Báo giá lập từ dự toán trong dự án (+ Mới mở danh sách dự án như app cũ mở trang tạo proposal).
class QuotesScreen extends StatefulWidget {
  const QuotesScreen({super.key, required this.isContractor, this.repo, this.onNew});
  final bool isContractor;
  final QuotesRepository? repo;

  /// + Mới: báo giá lập từ dự toán trong dự án → chuyển sang tab Dự án.
  final VoidCallback? onNew;

  @override
  State<QuotesScreen> createState() => _QuotesScreenState();
}

class _QuotesScreenState extends State<QuotesScreen> {
  late final _repo = widget.repo ?? getIt<QuotesRepository>();
  late final _loader = AsyncLoader<List<Json>>(
    _repo.listAll,
    cacheKey: 'quotes:all',
    cache: getIt.isRegistered<SwrCache>() ? getIt<SwrCache>() : null,
    tasks: getIt.isRegistered<BackgroundTasks>() ? getIt<BackgroundTasks>() : null,
    label: 'Tải báo giá',
  );

  /// null = tất cả.
  String? _status;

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

  void _openProject(Json q, {String? tab}) => context
      .push(
        '/projects/${q['projectId']}?name=${Uri.encodeQueryComponent('${q['projectName'] ?? ''}')}${tab == null ? '' : '&tab=$tab'}',
      )
      .then((_) => _loader.load());

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    body: SafeArea(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: UIConst.horizontalPadding.w, vertical: UIConst.verticalPadding.h),
        child: Column(
          children: [
            Row(
              children: [
                const Expanded(
                  child: AppText('Báo giá', fontSize: 26, fontWeight: FontWeight.w700, textAlign: TextAlign.left),
                ),
                if (widget.isContractor && widget.onNew != null)
                  AppButton(
                    key: const Key('new-quote'),
                    title: '+ Mới',
                    height: 36,
                    width: 80,
                    style: const AppButtonStyle(backgroundColor: ColorName.primary, textColor: Colors.white),
                    onPressed: () {
                      context.toast('Chọn dự án, mở tab Dự toán rồi bấm "Chuyển thành báo giá".');
                      widget.onNew!();
                    },
                  ),
              ],
            ),
            ValueListenableBuilder<LoadState<List<Json>>>(
              valueListenable: _loader,
              builder: (_, s, _) {
                final items = s.data ?? const <Json>[];
                final counts = <String, int>{};
                for (final q in items) {
                  counts['${q['status']}'] = (counts['${q['status']}'] ?? 0) + 1;
                }
                Widget chip(String? st, String label, int n) => Padding(
                  padding: EdgeInsets.only(right: 8.w),
                  child: GestureDetector(
                    key: Key('quote-chip-${st ?? 'all'}'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _status = st),
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
                      decoration: BoxDecoration(
                        color: _status == st ? ColorName.primary.withValues(alpha: 0.12) : Colors.transparent,
                        borderRadius: BorderRadius.circular(20.r),
                        border: Border.all(color: _status == st ? ColorName.primary : ColorName.grayCC, width: 1.5),
                      ),
                      child: AppText(
                        '$label $n',
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        textColor: _status == st ? ColorName.primary : ColorName.gray77,
                      ),
                    ),
                  ),
                );
                return Padding(
                  padding: EdgeInsets.only(top: 12.h, bottom: 4.h),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        chip(null, 'Tất cả', items.length),
                        for (final e in quoteStatus.entries)
                          if ((counts[e.key] ?? 0) > 0) chip(e.key, e.value.$1, counts[e.key]!),
                      ],
                    ),
                  ),
                );
              },
            ),
            Expanded(
              child: AsyncView<List<Json>>(
                loader: _loader,
                skeleton: const SkeletonList.cards(count: 3, lines: 4),
                isEmpty: (v) => v.isEmpty,
                empty: TabPlaceholder(
                  icon: Icons.description_outlined,
                  title: 'Chưa có báo giá',
                  message: widget.isContractor
                      ? 'Báo giá lập từ dự toán trong từng dự án (tab Dự toán → Chuyển thành báo giá).'
                      : 'Thợ chưa gửi báo giá nào.',
                ),
                builder: (_, items) {
                  final list = [
                    for (final q in items)
                      if (_status == null || q['status'] == _status) q,
                  ];
                  return ListView(
                    padding: EdgeInsets.only(top: 12.h),
                    children: [
                      for (final q in list) ...[
                        QuoteCard(
                          quote: q,
                          showProject: true,
                          onTap: () => openQuote(
                            context,
                            q,
                            isContractor: widget.isContractor,
                            onChanged: _loader.load,
                            onCreateChangeOrder: widget.isContractor
                                ? () {
                                    Navigator.of(context).pop();
                                    _openProject(q, tab: 'changeOrders');
                                  }
                                : null,
                          ).then((_) => _loader.load()),
                          onCreateChangeOrder: widget.isContractor && q['status'] == 'approved'
                              ? () => _openProject(q, tab: 'changeOrders')
                              : null,
                          menu: [
                            PullDownMenuItem(
                              onTap: () => _openProject(q),
                              title: 'Mở dự án',
                              icon: CupertinoIcons.folder,
                            ),
                            PullDownMenuItem(
                              onTap: () =>
                                  downloadPdf(context, '/v1/quotes/${q['id']}/pdf', 'bao-gia-v${q['version']}.pdf'),
                              title: 'Tải PDF',
                              icon: CupertinoIcons.doc,
                            ),
                          ],
                        ),
                        SizedBox(height: 12.h),
                      ],
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
