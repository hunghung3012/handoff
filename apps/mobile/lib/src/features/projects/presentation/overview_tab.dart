import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/maps/maps.dart';
import '../../clients/data/clients_repository.dart';
import '../../clients/domain/client.dart';
import '../../clients/presentation/clients_screen.dart' show ClientSheet;
import '../../direct_chat/presentation/direct_chat_screen.dart';
import '../../profile/profile_screen.dart';
import '../domain/project.dart';
import 'price_region_row.dart';

/// Tab Tổng quan (app cũ: _OverviewTab): thẻ khách / thợ, giá trị dự án, giấy tờ, vị trí.
/// Chỉ hiển thị số gateway trả (giá trị HĐ do estimator tính).
class OverviewTab extends StatefulWidget {
  const OverviewTab({super.key, required this.project, required this.isContractor, this.clients, this.onChanged});

  final Map<String, dynamic> project;
  final bool isContractor;
  final ClientsRepository? clients;
  final VoidCallback? onChanged;

  @override
  State<OverviewTab> createState() => _OverviewTabState();
}

class _OverviewTabState extends State<OverviewTab> {
  Client? _client;

  @override
  void initState() {
    super.initState();
    final id = widget.project['clientId'] as String?;
    if (widget.isContractor && id != null) {
      (widget.clients ?? getIt<ClientsRepository>()).get(id).then((r) {
        if (mounted) r.when(ok: (c) => setState(() => _client = c), err: (_) {});
      });
    }
  }

  /// App cũ: nút Edit trên thẻ Client details.
  Future<void> _editClient() async {
    final c = await ClientSheet.show(context, repo: widget.clients ?? getIt<ClientsRepository>(), client: _client);
    if (c != null && mounted) setState(() => _client = c);
  }

  String _vnd(num? v) => v == null ? '-' : 'VND ${v.toDouble().formattedPrice}';

  @override
  Widget build(BuildContext context) {
    final p = widget.project;
    final id = p['id'] as String;
    final st = ProjectStatus.fromCode(p['status'] as String);
    final contract = p['contract'] as Map<String, dynamic>?;
    final place = Place.tryParse(p['location']);
    final awaiting = p['clientUid'] == null;
    final docs = <Widget>[
      if (contract != null)
        _DocRow(
          label: 'Hợp đồng (PDF)',
          onTap: () => downloadPdf(context, '/v1/projects/$id/contract.pdf', 'hop-dong.pdf'),
        ),
      if (const [ProjectStatus.acceptance, ProjectStatus.warranty, ProjectStatus.closed].contains(st))
        _DocRow(
          label: 'Biên bản nghiệm thu (PDF)',
          onTap: () => downloadPdf(context, '/v1/projects/$id/acceptance.pdf', 'bien-ban-nghiem-thu.pdf'),
        ),
    ];
    return ListView(
      padding: tabListPadding(),
      children: [
        if (widget.isContractor)
          SectionCard(
            title: 'Thông tin khách',
            trailing: _ChatIconButton(projectId: id),
            actionLabel: _client == null ? null : 'Sửa',
            onActionTap: _editClient,
            child: Column(
              children: [
                DetailRow(icon: Icons.person_outline_rounded, label: _client?.name ?? 'Đang tải…'),
                if (_client?.differentSelfName != null) ...[
                  SizedBox(height: 6.h),
                  Padding(
                    padding: EdgeInsets.only(left: 38.w),
                    child: AppText('Khách tự đặt: ${_client!.differentSelfName}',
                        fontSize: 13, textColor: ColorName.primary, textAlign: TextAlign.left),
                  ),
                ],
                SizedBox(height: 18.h),
                DetailRow(
                  icon: Icons.phone_outlined,
                  label: _client?.phone?.isNotEmpty == true ? displayPhone(_client!.phone) : 'Chưa có SĐT',
                ),
                SizedBox(height: 18.h),
                DetailRow(
                  icon: Icons.email_outlined,
                  label: _client?.email?.isNotEmpty == true ? _client!.email! : 'Chưa có email',
                ),
                SizedBox(height: 18.h),
                DetailRow(
                  icon: awaiting ? Icons.person_off_outlined : Icons.how_to_reg_outlined,
                  label: awaiting ? 'Chờ khách nhận lời mời' : 'Khách đã vào dự án',
                  color: awaiting ? Colors.orange.shade800 : Colors.green.shade700,
                ),
              ],
            ),
          )
        else
          SectionCard(
            title: 'Thợ phụ trách',
            trailing: _ChatIconButton(projectId: id),
            actionLabel: 'Xem',
            onActionTap: () => showContractorCard(context, id),
            child: const DetailRow(icon: Icons.engineering_outlined, label: 'Thông tin liên hệ, chuyên môn, đánh giá'),
          ),
        SizedBox(height: 16.h),
        if (widget.isContractor && p['region'] != null)
          PriceRegionRow(project:p, onChanged:widget.onChanged),
        SectionCard(
          title: 'Giá trị dự án',
          trailing: Icon(Icons.info_outline, size: 20.sp, color: ColorName.gray77),
          child: contract == null
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SummaryRow(label: 'Trạng thái', value: st.label),
                    SizedBox(height: 12.h),
                    const SummaryRow(label: 'Hợp đồng', value: 'Chưa ký'),
                    SizedBox(height: 12.h),
                    AppText(
                      'Giá trị có khi khách duyệt báo giá (tab Báo giá).',
                      fontSize: 13,
                      textColor: ColorName.gray99,
                      textAlign: TextAlign.left,
                      maxLines: 2,
                    ),
                  ],
                )
              : Column(
                  children: [
                    SummaryRow(label: 'Giá trị lúc ký', value: _vnd(contract['amountVnd'] as num?)),
                    SizedBox(height: 12.h),
                    SummaryRow(label: 'Phát sinh đã duyệt', value: _vnd((contract['changeOrdersVnd'] as num?) ?? 0)),
                    SizedBox(height: 12.h),
                    Divider(color: ColorName.whiteEE, height: 1),
                    SizedBox(height: 12.h),
                    SummaryRow(
                      label: 'Giá trị hiện tại',
                      value: _vnd((contract['totalVnd'] ?? contract['amountVnd']) as num?),
                      bold: true,
                    ),
                  ],
                ),
        ),
        if (docs.isNotEmpty) ...[
          SizedBox(height: 16.h),
          SectionCard(
            title: 'Giấy tờ',
            child: Column(children: docs),
          ),
        ],
        SizedBox(height: 16.h),
        SectionCard(
          title: 'Vị trí công trình',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DetailRow(icon: Icons.location_on_outlined, label: (p['address'] as String?) ?? ''),
              if (place != null) ...[SizedBox(height: 8.h), PlacePreview(place: place, height: 120)],
            ],
          ),
        ),
      ],
    );
  }
}

class _ChatIconButton extends StatelessWidget {
  const _ChatIconButton({required this.projectId});
  final String projectId;

  @override
  Widget build(BuildContext context) => AppCircleButton(
    key: const Key('overview-chat'),
    backgroundColor: ColorName.primary.withValues(alpha: 0.1),
    icon: const Icon(Icons.chat_bubble_outline_rounded, color: ColorName.primary),
    onTap: () => openDirectChat(context, projectId: projectId),
  );
}

class _DocRow extends StatelessWidget {
  const _DocRow({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: EdgeInsets.symmetric(vertical: 8.h),
      child: Row(
        children: [
          Assets.icons.icProposal.svg(width: 22.w, color: ColorName.primary),
          SizedBox(width: 14.w),
          Expanded(
            child: AppText(label, fontSize: 16, fontWeight: FontWeight.w500, textAlign: TextAlign.left),
          ),
          Icon(Icons.download_rounded, color: ColorName.primary, size: 22.w),
        ],
      ),
    ),
  );
}
