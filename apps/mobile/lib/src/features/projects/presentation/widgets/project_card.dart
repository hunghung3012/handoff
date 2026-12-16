part of '../projects_screen.dart';

/// Thẻ dự án (chép từ app cũ): ngày, ⋮, tên, giá trị to, các nhãn trạng thái / khách / vị trí / lời mời.
class ProjectCard extends StatelessWidget {
  const ProjectCard({
    super.key,
    required this.project,
    required this.onTap,
    required this.onTapProjectStatus,
    this.isContractor = true,
  });

  final Project project;
  final VoidCallback onTap;
  final VoidCallback onTapProjectStatus;
  final bool isContractor;

  static const _valueHint = {'contract': 'Giá trị HĐ', 'quote': 'Theo báo giá', 'estimate': 'Theo dự toán'};

  @override
  Widget build(BuildContext context) {
    final st = project.projectStatus;
    final hasValue = project.valueVnd != null;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        key: Key('project-${project.id}'),
        margin: EdgeInsets.only(bottom: 16.h),
        padding: EdgeInsets.all(16.w),
        decoration: BoxDecoration(
          color: ColorName.primary.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(20.r),
          border: Border.all(color: ColorName.primary.withValues(alpha: 0.5), width: 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                AppText(
                  project.createdAt.localized,
                  fontSize: 12,
                  textColor: ColorName.gray99,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0.5,
                ),
                _CardMenu(onOpen: onTap, onStatus: isContractor ? onTapProjectStatus : null),
              ],
            ),
            SizedBox(height: 10.h),
            AppText(
              project.name,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              textColor: ColorName.black33,
              textAlign: TextAlign.left,
              maxLines: 2,
            ),
            SizedBox(height: 12.h),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Flexible(
                  child: AppText(
                    hasValue ? 'VND ${project.valueVnd!.toDouble().formattedPrice}' : 'Chưa có giá',
                    fontSize: hasValue ? 22 : 18,
                    fontWeight: FontWeight.w800,
                    textColor: hasValue ? ColorName.black07 : ColorName.gray99,
                    textAlign: TextAlign.left,
                    enableAutoResize: true,
                    maxLines: 1,
                  ),
                ),
                if (hasValue && _valueHint[project.valueSource] != null)
                  AppText(
                    _valueHint[project.valueSource],
                    fontSize: 12,
                    textColor: ColorName.gray99,
                    padding: EdgeInsets.only(left: 8.w, bottom: 3.h),
                  ),
              ],
            ),
            SizedBox(height: 20.h),
            Wrap(
              spacing: 8.w,
              runSpacing: 10.h,
              children: [
                _InfoTag(
                  key: const Key('status-tag'),
                  icon: Icons.radio_button_unchecked,
                  label: st.label,
                  iconColor: st.color,
                  onTap: onTapProjectStatus,
                ),
                _InfoTag(
                  icon: isContractor ? Icons.person_outline_rounded : Icons.engineering_outlined,
                  label: project.counterpartName ?? (isContractor ? 'Khách' : 'Thợ'),
                ),
                _InfoTag(icon: Icons.location_on_outlined, label: project.address.isEmpty ? 'Vị trí' : project.address),
                if (isContractor)
                  project.awaitingClient
                      ? const _InfoTag(icon: Icons.person_off_outlined, label: 'Chờ khách nhận lời mời')
                      : const _InfoTag(icon: Icons.how_to_reg_outlined, label: 'Khách đã vào dự án'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CardMenu extends StatelessWidget {
  const _CardMenu({required this.onOpen, this.onStatus});
  final VoidCallback onOpen;
  final VoidCallback? onStatus;

  @override
  Widget build(BuildContext context) => PullDownButton(
    itemBuilder: (_) => [
      PullDownMenuItem(onTap: onOpen, title: 'Mở dự án', icon: CupertinoIcons.arrow_right_circle),
      if (onStatus != null) PullDownMenuItem(onTap: onStatus, title: 'Đổi trạng thái', icon: CupertinoIcons.circle),
    ],
    buttonBuilder: (_, showMenu) => GestureDetector(
      onTap: showMenu,
      behavior: HitTestBehavior.opaque,
      child: Icon(Icons.more_vert, size: 20.w, color: ColorName.black33),
    ),
  );
}

class _InfoTag extends StatelessWidget {
  const _InfoTag({super.key, required this.icon, required this.label, this.onTap, this.iconColor});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 6.h),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30.r),
        border: Border.all(color: ColorName.grayF0, width: 1.2),
        color: ColorName.whiteFE,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16.w, color: iconColor ?? ColorName.gray77),
          SizedBox(width: 6.w),
          Flexible(
            child: AppText(
              label,
              fontSize: 13,
              textColor: ColorName.black33,
              fontWeight: FontWeight.w600,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Khung chờ thẻ dự án (shimmer, chép từ app cũ).
class ProjectShimmerLoadingCard extends StatelessWidget {
  const ProjectShimmerLoadingCard({super.key});

  @override
  Widget build(BuildContext context) => Container(
    margin: EdgeInsets.only(bottom: 16.h),
    padding: EdgeInsets.all(16.w),
    decoration: BoxDecoration(
      color: ColorName.whiteFE,
      borderRadius: BorderRadius.circular(20.r),
      border: Border.all(color: ColorName.grayE8, width: 1),
    ),
    child: sh.Shimmer.fromColors(
      baseColor: ColorName.grayF3,
      highlightColor: ColorName.grayE8,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              ShimmerBox(height: 14.h, width: 80.w),
              ShimmerBox(height: 18.h, width: 18.w, isCircle: true),
            ],
          ),
          SizedBox(height: 10.h),
          ShimmerBox(height: 22.h, width: 220.w),
          SizedBox(height: 12.h),
          ShimmerBox(height: 28.h, width: 140.w),
          SizedBox(height: 20.h),
          Wrap(
            spacing: 8.w,
            runSpacing: 10.h,
            children: [
              for (final w in [60.0, 80.0, 140.0, 90.0])
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 6.h),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(30.r),
                    border: Border.all(color: ColorName.grayE8, width: 1.2),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ShimmerBox(height: 16.w, width: 16.w, isCircle: true),
                      SizedBox(width: 6.w),
                      ShimmerBox(height: 13.h, width: w.w),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
  );
}
