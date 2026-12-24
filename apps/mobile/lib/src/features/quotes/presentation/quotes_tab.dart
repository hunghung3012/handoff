import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:pull_down_button/pull_down_button.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../data/quotes_repository.dart';
import 'quote_detail_screen.dart';
import 'quote_widgets.dart';

/// Mở chi tiết báo giá; trả về khi đóng.
Future<void> openQuote(
  BuildContext context,
  Json q, {
  required bool isContractor,
  VoidCallback? onChanged,
  VoidCallback? onCreateChangeOrder,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => QuoteDetailScreen(
      quote: q,
      isContractor: isContractor,
      onChanged: onChanged,
      onCreateChangeOrder: onCreateChangeOrder,
    ),
  ),
);

/// Tab Báo giá trong dự án (app cũ: ProposalTab ở chi tiết dự án): thẻ từng version, chạm → chi tiết (sửa / gửi /
/// duyệt). Đã duyệt: nút "Tạo phát sinh" (E1/E3 thợ, E5 khách).
class QuotesTab extends StatefulWidget {
  const QuotesTab({
    super.key,
    required this.projectId,
    required this.isContractor,
    this.onChanged,
    this.onCreateChangeOrder,
    this.repo,
  });
  final String projectId;
  final bool isContractor;

  /// Báo giá đổi trạng thái (vd. duyệt → dự án contracted): màn cha tải lại tab khác.
  final VoidCallback? onChanged;

  /// Thợ bấm "Tạo phát sinh" trên báo giá đã duyệt: màn cha chuyển sang tab Phát sinh.
  final VoidCallback? onCreateChangeOrder;
  final QuotesRepository? repo;

  @override
  State<QuotesTab> createState() => QuotesTabState();
}

class QuotesTabState extends State<QuotesTab> {
  late final _repo = widget.repo ?? getIt<QuotesRepository>();
  late final _loader = AsyncLoader<List<Json>>(
    () => _repo.list(widget.projectId),
    cacheKey: 'quotes:${widget.projectId}',
    cache: getIt.isRegistered<SwrCache>() ? getIt<SwrCache>() : null,
    tasks: getIt.isRegistered<BackgroundTasks>() ? getIt<BackgroundTasks>() : null,
    label: 'Tải báo giá',
  );

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void dispose() {
    _loader.dispose();
    super.dispose();
  }

  Future<void> reload() => _loader.load();

  void _createCo(BuildContext ctx) => widget.onCreateChangeOrder?.call();

  /// F1 [4]: dự án có thể dựng lại tab sau khi Sửa, trước khi thợ gửi bản mới.
  Future<void> _open(Json q) async {
    final changed = widget.onChanged;
    final create = widget.onCreateChangeOrder;
    final navigator = Navigator.of(context);
    await openQuote(
      context,
      q,
      isContractor: widget.isContractor,
      onChanged: () {
        changed?.call();
        if (mounted) reload();
      },
      onCreateChangeOrder: create == null ? null : () {
        navigator.pop();
        create();
      },
    );
    if (mounted) await reload();
  }

  @override
  Widget build(BuildContext context) => AsyncView<List<Json>>(
    loader: _loader,
    skeleton: const SkeletonList.cards(count: 2, lines: 4),
    isEmpty: (q) => q.isEmpty,
    empty: TabPlaceholder(
      icon: Icons.description_outlined,
      title: 'Chưa có báo giá',
      message: widget.isContractor
          ? 'Mở tab Dự toán, bấm "Chuyển thành báo giá" trên 1 dự toán.'
          : 'Thợ chưa gửi báo giá.',
    ),
    builder: (_, quotes) => ListView(
      padding: tabListPadding(),
      children: [
        for (final q in quotes) ...[
          QuoteCard(
            quote: q,
            onTap: () => _open(q),
            onCreateChangeOrder: widget.isContractor && q['status'] == 'approved' && widget.onCreateChangeOrder != null
                ? () => _createCo(context)
                : null,
            menu: [
              PullDownMenuItem(
                onTap: () => downloadPdf(context, '/v1/quotes/${q['id']}/pdf', 'bao-gia-v${q['version']}.pdf'),
                title: 'Tải PDF',
                icon: CupertinoIcons.doc,
              ),
            ],
          ),
          SizedBox(height: 12.h),
        ],
      ],
    ),
  );
}
