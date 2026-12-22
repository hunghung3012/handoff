part of '../assistant_chat_screen.dart';

// Màn trống + gợi ý bắt đầu chép từ app cũ (chat/presentation/widgets); tin nhắn, câu hỏi, ô nhập dùng bộ khung
// chat AI chung (C6 [6]); ở đây chỉ còn phần riêng của chat dự toán (thẻ kết quả, ảnh, vị trí, cuộc đã chốt).

// ─────────────────────────────────────────────────────────
// Màn trống: gợi ý bắt đầu
// ─────────────────────────────────────────────────────────

class _EmptyBody extends StatelessWidget {
  const _EmptyBody({required this.onPick});
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64.w,
                height: 64.w,
                decoration: BoxDecoration(
                  color: ColorName.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(18.r),
                ),
                child: Icon(Icons.home_work_rounded, size: 34.sp, color: ColorName.primary),
              ),
              AppText(
                'Mô tả nhu cầu, nêu tên vật liệu hoặc gửi ảnh vật liệu mẫu.\nTrợ lý chỉ gợi ý sản phẩm có trong catalog.',
                fontSize: 13,
                textColor: ColorName.gray77,
                maxLines: 3,
                padding: EdgeInsets.fromLTRB(32.w, 14.h, 32.w, 0),
              ),
            ],
          ),
        ),
      ),
      Padding(
        padding: EdgeInsets.symmetric(vertical: 12.h).copyWith(left: UIConst.horizontalPadding.w),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppText(
              'Bắt đầu nhanh',
              fontSize: 13,
              fontWeight: FontWeight.w500,
              textColor: ColorName.gray99,
              padding: EdgeInsets.only(bottom: 10.h),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (title, prompt) in _starters)
                    Padding(
                      padding: EdgeInsets.only(right: 8.w),
                      child: _SuggestionChip(key: Key('starter-$title'), title: title, onTap: () => onPick(prompt)),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

class _SuggestionChip extends StatelessWidget {
  const _SuggestionChip({super.key, required this.title, required this.onTap});
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    behavior: HitTestBehavior.opaque,
    child: Container(
      height: 50.h,
      width: 110.w,
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 4.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(color: ColorName.grayCC),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 6, offset: const Offset(0, 2))],
      ),
      child: Center(
        child: AppText(
          title,
          fontSize: 13,
          fontWeight: FontWeight.w500,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          enableAutoResize: true,
        ),
      ),
    ),
  );
}

// ─────────────────────────────────────────────────────────
// Tin nhắn
// ─────────────────────────────────────────────────────────

const _eventText = {
  'proposal_confirmed': 'Danh sách ổn',
  'image_declined': 'Không cần ảnh',
  'image_requested': 'Tạo ảnh minh hoạ',
};

/// Ảnh thợ gửi kèm tin (ảnh vật liệu mẫu).
class _UserPhoto extends StatelessWidget {
  const _UserPhoto({required this.photo});
  final AttachedPhoto photo;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(10.r),
    child: Image.network(
      photo.thumbUrl,
      width: 160.w,
      height: 160.w,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => SizedBox(
        width: 160.w,
        height: 60.h,
        child: const Icon(Icons.image_outlined, color: Colors.white),
      ),
    ),
  );
}

/// AI hỏi có tạo ảnh minh hoạ không: 2 nút, bấm là làm ngay.
class _ImageOffer extends StatelessWidget {
  const _ImageOffer({required this.options, required this.onPick});
  final List<String> options;
  final ValueChanged<bool> onPick;

  @override
  Widget build(BuildContext context) {
    Widget chip(Key key, String label, bool yes) => ActionChip(
      key: key,
      label: AppText(label, fontSize: 13, textColor: yes ? ColorName.white : ColorName.black33),
      backgroundColor: yes ? ColorName.primary : ColorName.white,
      side: BorderSide(color: yes ? ColorName.primary : ColorName.grayE8),
      shape: const StadiumBorder(),
      visualDensity: VisualDensity.compact,
      onPressed: () => onPick(yes),
    );
    return Wrap(
      spacing: 6.w,
      runSpacing: 4.h,
      children: [chip(const Key('image-yes'), options.first, true), chip(const Key('image-no'), options.last, false)],
    );
  }
}

/// Ảnh minh hoạ AI tạo (hoặc ảnh tạm khi chưa có dịch vụ tạo ảnh).
class _GeneratedImage extends StatelessWidget {
  const _GeneratedImage({required this.image, required this.caption, required this.placeholder});
  final AttachedPhoto? image;
  final String caption;
  final bool placeholder;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (image case final img?)
        ClipRRect(
          borderRadius: BorderRadius.circular(12.r),
          child: Image.network(
            img.url ?? img.thumbUrl,
            key: const Key('generated-image'),
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => SizedBox(
              height: 120.h,
              child: const Center(child: Icon(Icons.broken_image_outlined)),
            ),
          ),
        ),
      SizedBox(height: 4.h),
      AppText(
        caption + (placeholder ? ' · ảnh tạm' : ''),
        fontSize: 12,
        textColor: ColorName.gray55,
        textAlign: TextAlign.left,
      ),
    ],
  );
}

/// 📍 địa chỉ công trình trên ô nhập (như app cũ).
class _LocationLine extends StatelessWidget {
  const _LocationLine(this.location);
  final String location;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.location_on_outlined, size: 14.sp, color: ColorName.primary),
        SizedBox(width: 4.w),
        Flexible(
          child: AppText(
            location,
            fontSize: 12,
            fontWeight: FontWeight.w500,
            textColor: ColorName.gray55,
            textAlign: TextAlign.left,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
  );
}

/// C5 [6]: tin AI vừa về thay bubble tạm thì hiện dần 250 ms; còn lại hiện ngay. Không đổi bố cục / không cắt khung
/// (form trả lời bên trong bấm được ngay).
class _FadeIn extends StatefulWidget {
  const _FadeIn({super.key, required this.enabled, required this.child});
  final bool enabled;
  final Widget child;

  @override
  State<_FadeIn> createState() => _FadeInState();
}

class _FadeInState extends State<_FadeIn> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 250), value: 1);

  @override
  void initState() {
    super.initState();
    if (widget.enabled) _c.forward(from: 0);
  }

  @override
  void didUpdateWidget(_FadeIn old) {
    super.didUpdateWidget(old);
    if (widget.enabled && !old.enabled) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: _c, child: widget.child);
}

/// Thẻ kết quả (app cũ: _EstimatorCard) trên khung `AiResultCard`: nhãn phiên bản, số to, 📍 vị trí + số khu vực,
/// nút xem. Số to là số vật liệu (AI không ra tiền; tiền có khi áp vào dự toán).
class _ResultCard extends StatelessWidget {
  const _ResultCard({
    required this.items,
    required this.dropped,
    required this.current,
    required this.onReview,
    this.location,
  });

  final List<ProposalLine> items;
  final List<String> dropped;
  final bool current;
  final String? location;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context) {
    final rooms = {for (final l in items) l.room ?? l.roomId};
    return Padding(
      // Thẳng lề với bong bóng AI (avatar 28 + 8).
      padding: EdgeInsets.only(left: 36.w),
      child: AiResultCard(
        key: Key(current ? 'result-current' : 'result-old'),
        title: 'Vật liệu đề xuất',
        icon: Icons.inventory_2_outlined,
        badge: Container(
          padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 3.h),
          decoration: BoxDecoration(
            color: (current ? ColorName.primary : ColorName.gray99).withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(20.r),
          ),
          child: AppText(
            current ? 'Bản hiện tại' : 'Bản trước',
            fontSize: 11,
            fontWeight: FontWeight.w500,
            textColor: current ? ColorName.primary : ColorName.gray77,
          ),
        ),
        action: AppButton(
          key: const Key('proposal-review'),
          title: 'Xem danh sách',
          height: 42,
          style: const AppButtonStyle(backgroundColor: ColorName.primary, radius: 30),
          onPressed: onReview,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          spacing: 6.h,
          children: [
            AppText(
              '${items.length} vật liệu',
              textAlign: TextAlign.left,
              fontWeight: FontWeight.w700,
              fontSize: 26,
              textColor: ColorName.black07,
              maxLines: 1,
            ),
            Row(
              children: [
                Icon(Icons.location_on_outlined, size: 14.sp, color: ColorName.primary),
                SizedBox(width: 4.w),
                Expanded(
                  child: AppText(
                    location ?? 'Dự án',
                    textAlign: TextAlign.left,
                    fontSize: 13,
                    textColor: ColorName.gray55,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                AppText(
                  '${rooms.length} khu vực',
                  textAlign: TextAlign.right,
                  fontSize: 13,
                  textColor: ColorName.gray55,
                ),
              ],
            ),
            if (dropped.isNotEmpty)
              AppText(
                'Đã bỏ ${dropped.length} gợi ý không có trong catalog.',
                fontSize: 12,
                textColor: Colors.orange.shade800,
                textAlign: TextAlign.left,
              ),
          ],
        ),
      ),
    );
  }
}

/// Cuộc đã chốt gửi khách: không chat tiếp, mời mở cuộc mới.
class _FinalizedBar extends StatelessWidget {
  const _FinalizedBar({required this.onNew});
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: ColorName.whiteEE)),
    ),
    padding: EdgeInsets.symmetric(vertical: 10.h, horizontal: 16.w),
    child: Row(
      children: [
        Icon(Icons.check_circle, color: Colors.green, size: 20.sp),
        SizedBox(width: 8.w),
        const Expanded(
          child: AppText('Đã chốt gửi khách', fontWeight: FontWeight.w600, textAlign: TextAlign.left),
        ),
        AppButton(key: const Key('new-chat'), title: 'Cuộc mới', width: 100, height: 36, onPressed: onNew),
      ],
    ),
  );
}
