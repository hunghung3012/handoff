import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:pull_down_button/pull_down_button.dart';

import '../../../common/common.dart';
import '../../../common/widgets/on_behalf_dialog.dart';
import '../data/quotes_repository.dart';

/// Trạng thái báo giá (máy trạng thái ở gateway): nhãn + màu chip (app cũ: ProposalStatus.color).
const quoteStatus = <String, (String, Color)>{
  'draft': ('Nháp', Color(0xFF9CA3AF)),
  'sent': ('Đã gửi khách', Color(0xFF3B82F6)),
  'approved': ('Đã duyệt', Color(0xFF22C55E)),
  'rejected': ('Khách từ chối', Color(0xFFEF4444)),
  'revision_requested': ('Khách yêu cầu sửa', Color(0xFFF59E0B)),
  'expired': ('Hết hạn', Color(0xFF6B7280)),
  'superseded': ('Đã thay thế', Color(0xFF6B7280)),
};

/// Báo giá ở các trạng thái này lập version mới được (gateway kiểm lại).
const revisableQuote = {'revision_requested', 'rejected', 'expired'};

String quoteTitle(Json q) {
  final t = ((q['terms'] as Json?)?['title'] as String?)?.trim() ?? '';
  return t.isNotEmpty ? t : 'Báo giá v${q['version']}';
}

/// 'YYYY-MM-DD' → dd/MM/yyyy.
String dayVn(String? iso) {
  final d = DateTime.tryParse(iso ?? '');
  return d == null ? '' : d.localized;
}

/// Thẻ báo giá (app cũ: _ProposalCard ở chi tiết dự án + ProposalCard ở tab Proposals).
class QuoteCard extends StatelessWidget {
  const QuoteCard({
    super.key,
    required this.quote,
    required this.onTap,
    this.showProject = false,
    this.onCreateChangeOrder,
    this.menu = const [],
  });

  final Json quote;
  final VoidCallback onTap;

  /// Tab Báo giá toàn cục: thêm dòng tên dự án.
  final bool showProject;

  /// Báo giá đã duyệt (thợ): nút "Tạo phát sinh" như app cũ.
  final VoidCallback? onCreateChangeOrder;
  final List<PullDownMenuEntry> menu;

  @override
  Widget build(BuildContext context) {
    final q = quote;
    final st = quoteStatus[q['status']] ?? ('${q['status']}', ColorName.gray77);
    final t = (q['terms'] as Json?) ?? const {};
    final start = dayVn(t['startDate'] as String?), end = dayVn(t['endDate'] as String?);
    final intro = (t['intro'] as String?)?.trim() ?? '';
    return SectionCard(
      key: Key('quote-${q['id']}'),
      onTap: onTap,
      title: quoteTitle(q),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: StatusPill(label: st.$1, color: st.$2)),
          SizedBox(width: 8.w),
          PullDownButton(
            itemBuilder: (_) => [PullDownMenuItem(onTap: onTap, title: 'Mở', icon: CupertinoIcons.doc_text), ...menu],
            buttonBuilder: (_, show) => GestureDetector(
              onTap: show,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 4.h),
                child: Icon(Icons.more_vert_rounded, size: 22.sp, color: ColorName.gray77),
              ),
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showProject) ...[
            DetailRow(icon: Icons.work_outline_rounded, label: '${q['projectName'] ?? ''}'),
            SizedBox(height: 12.h),
          ],
          DetailRow(
            icon: Icons.calendar_today_outlined,
            label: start.isNotEmpty
                ? (end.isNotEmpty ? '$start - $end' : 'Khởi công $start')
                : 'Lập ngày ${dayVn(q['createdAt'] as String?)} · v${q['version']}',
          ),
          SizedBox(height: 12.h),
          DetailRow(
            icon: Icons.description_outlined,
            label: intro.isNotEmpty ? intro : 'Chưa có lời nhắn cho khách',
            maxLines: 2,
          ),
          SizedBox(height: 12.h),
          DetailRow(
            icon: Icons.payments_outlined,
            label: 'VND ${((q['amountVnd'] as num?) ?? 0).toDouble().formattedPrice}',
          ),
          if (q['onBehalf'] case final Json evidence) OnBehalfLabel(evidence),
          if (onCreateChangeOrder != null) ...[
            SizedBox(height: 16.h),
            AppButton(
              key: Key('create-co-${q['id']}'),
              height: 40,
              width: double.infinity,
              title: 'Tạo phát sinh',
              onPressed: onCreateChangeOrder,
              prefixIcon: Icon(Icons.note_add_outlined, color: Colors.white, size: 18.sp),
              spacing: 8,
            ),
          ],
        ],
      ),
    );
  }
}
