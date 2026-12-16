import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../home/presentation/settings_sheet.dart';
import '../data/invites_repository.dart';
import '../domain/invite.dart';

/// A6: khách chấp nhận / từ chối lời mời (chấp nhận mới vào được dự án, ADR-0003).
/// Giao diện cùng bộ với app cũ: tiêu đề to + ⚙, thẻ viền xanh như thẻ dự án, nút Chấp nhận / Từ chối.
class InvitesScreen extends StatefulWidget {
  const InvitesScreen({super.key, this.repo});
  final InvitesRepository? repo;

  @override
  State<InvitesScreen> createState() => _InvitesScreenState();
}

class _InvitesScreenState extends State<InvitesScreen> {
  late final _repo = widget.repo ?? getIt<InvitesRepository>();
  late final _loader = AsyncLoader<List<Invite>>(
    _repo.mine,
    cacheKey: 'invites:mine',
    cache: getIt.isRegistered<SwrCache>() ? getIt<SwrCache>() : null,
    tasks: getIt.isRegistered<BackgroundTasks>() ? getIt<BackgroundTasks>() : null,
    label: 'Tải lời mời',
  );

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

  Future<void> _respond(Invite i, bool accept) async {
    final r = accept ? await _repo.accept(i.id) : await _repo.decline(i.id);
    if (!mounted) return;
    context.toast(r.when(ok: (_) => accept ? 'Đã vào dự án ${i.projectName}' : 'Đã từ chối', err: (e) => e.message));
    await _loader.load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: UIConst.horizontalPadding.w, vertical: UIConst.verticalPadding.h),
        child: Column(
          children: [
            Row(
              children: [
                const Expanded(
                  child: AppText('Lời mời', fontSize: 26, fontWeight: FontWeight.w700, textAlign: TextAlign.left),
                ),
                AppCircleButton(
                  key: const Key('open-settings'),
                  icon: Icon(Icons.settings_outlined, size: 18.sp, color: ColorName.gray55),
                  onTap: () => SettingsSheet.show(context),
                  padding: 9.w,
                ),
              ],
            ),
            SizedBox(height: 12.h),
            Expanded(
              child: AsyncView<List<Invite>>(
                loader: _loader,
                skeleton: const SkeletonList.cards(count: 2, lines: 2),
                isEmpty: (items) => items.isEmpty,
                empty: const TabPlaceholder(
                  icon: Icons.mail_outline,
                  title: 'Không có lời mời',
                  message: 'Khi thợ tạo dự án với SĐT của anh/chị, lời mời sẽ hiện ở đây.',
                ),
                builder: (_, items) => ListView(
                  children: [
                    for (final i in items)
                      Container(
                        key: Key('invite-${i.id}'),
                        margin: EdgeInsets.only(bottom: 16.h),
                        padding: EdgeInsets.all(16.w),
                        decoration: BoxDecoration(
                          color: ColorName.primary.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(20.r),
                          border: Border.all(color: ColorName.primary.withValues(alpha: 0.5)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const AppText(
                              'Lời mời vào dự án',
                              fontSize: 12,
                              textColor: ColorName.gray99,
                              fontWeight: FontWeight.w500,
                            ),
                            SizedBox(height: 10.h),
                            AppText(
                              i.projectName,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              textColor: ColorName.black33,
                              textAlign: TextAlign.left,
                              maxLines: 2,
                            ),
                            SizedBox(height: 8.h),
                            Row(
                              children: [
                                Icon(Icons.location_on_outlined, size: 16.w, color: ColorName.gray77),
                                SizedBox(width: 6.w),
                                Expanded(
                                  child: AppText(
                                    i.projectAddress,
                                    fontSize: 13,
                                    textColor: ColorName.black33,
                                    textAlign: TextAlign.left,
                                    maxLines: 2,
                                  ),
                                ),
                              ],
                            ),
                            SizedBox(height: 16.h),
                            Row(
                              children: [
                                Expanded(
                                  child: AppButton(
                                    key: Key('decline-${i.id}'),
                                    title: 'Từ chối',
                                    height: 40,
                                    buttonType: ButtonType.outline,
                                    onPressed: () => _respond(i, false),
                                  ),
                                ),
                                SizedBox(width: 10.w),
                                Expanded(
                                  child: AppButton(
                                    key: Key('accept-${i.id}'),
                                    title: 'Chấp nhận',
                                    height: 40,
                                    onPressed: () => _respond(i, true),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
