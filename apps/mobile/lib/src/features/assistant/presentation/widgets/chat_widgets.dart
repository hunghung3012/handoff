part of '../assistant_chat_screen.dart';

// Chép từ app cũ (chat/presentation/widgets): message_bubble, suggestion_chip, typing_indicator, location_widget,
// bot_avatar; nội dung theo loại tin của trợ lý Handoff (chữ, câu hỏi, thẻ vật liệu, ảnh).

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

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    required this.latest,
    required this.currentResult,
    required this.busy,
    required this.finalized,
    required this.onAnswer,
    required this.onReview,
    required this.onImage,
    this.location,
  });

  final ChatMessage message;

  /// Chỉ tin cuối cùng mới bấm được câu trả lời nhanh.
  final bool latest;

  /// Tin chứa thẻ kết quả mới nhất ("Bản hiện tại").
  final bool currentResult;
  final bool busy;
  final bool finalized;
  final String? location;
  final ValueChanged<String> onAnswer;
  final VoidCallback onReview;
  final ValueChanged<bool> onImage;

  @override
  Widget build(BuildContext context) {
    // ── Tin thợ: bong bóng xanh bên phải ─────────────────
    if (message.isUser) {
      final text = message.text ?? _eventText[message.event] ?? '';
      return Padding(
        padding: EdgeInsets.only(bottom: 12.h),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Flexible(
              child: Container(
                constraints: BoxConstraints(maxWidth: 0.72.sw),
                padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 10.h),
                decoration: BoxDecoration(
                  color: ColorName.primary,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(18.r),
                    topRight: Radius.circular(18.r),
                    bottomLeft: Radius.circular(18.r),
                    bottomRight: Radius.circular(4.r),
                  ),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 6, offset: const Offset(0, 2)),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (message.photo case final p?)
                      Padding(
                        padding: EdgeInsets.only(bottom: 6.h),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10.r),
                          child: Image.network(
                            p.thumbUrl,
                            width: 160.w,
                            height: 160.w,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => SizedBox(
                              width: 160.w,
                              height: 60.h,
                              child: const Icon(Icons.image_outlined, color: Colors.white),
                            ),
                          ),
                        ),
                      ),
                    if (text.isNotEmpty)
                      AppText(text, textColor: Colors.white, textAlign: TextAlign.left, maxLines: null),
                  ],
                ),
              ),
            ),
            SizedBox(width: 4.w),
          ],
        ),
      );
    }
    // ── Tin AI: chữ thường hoặc thẻ, không viền / không avatar ─
    return Padding(
      padding: EdgeInsets.only(bottom: 12.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final c in message.contents)
            Padding(
              padding: EdgeInsets.only(bottom: 8.h),
              child: _content(c),
            ),
        ],
      ),
    );
  }

  Widget _content(Content c) {
    final active = latest && !busy && !finalized;
    return switch (c) {
      TextContent(:final text) => AppText(
        text,
        textColor: ColorName.black07,
        textAlign: TextAlign.left,
        maxLines: null,
        height: 1.35,
      ),
      ObservationContent(:final text) => AppText(
        'Ảnh: $text',
        textColor: ColorName.gray77,
        fontStyle: FontStyle.italic,
        textAlign: TextAlign.left,
        maxLines: null,
      ),
      InquiryContent(:final questions) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final q in questions) ...[
            Padding(
              padding: EdgeInsets.only(bottom: 6.h),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    margin: EdgeInsets.only(top: 6.h),
                    width: 6.w,
                    height: 6.w,
                    decoration: const BoxDecoration(color: ColorName.primary, shape: BoxShape.circle),
                  ),
                  SizedBox(width: 8.w),
                  Expanded(
                    child: AppText(q.text, textColor: ColorName.black07, textAlign: TextAlign.left, maxLines: null),
                  ),
                ],
              ),
            ),
            // Trả lời nhanh: chỉ hiện ở câu hỏi mới nhất (gõ tự do vẫn được như app cũ).
            if (active && q.options.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(left: 14.w, bottom: 8.h),
                child: Wrap(
                  spacing: 6.w,
                  runSpacing: 6.h,
                  children: [
                    for (final o in q.options)
                      _AnswerChip(key: Key('answer-${q.id}-$o'), label: o, onTap: () => onAnswer(o)),
                  ],
                ),
              ),
          ],
        ],
      ),
      MaterialsContent(:final items, :final dropped) => _ResultCard(
        items: items,
        dropped: dropped,
        current: currentResult,
        location: location,
        onReview: onReview,
      ),
      ImageOfferContent(:final options) =>
        active
            ? Wrap(
                spacing: 6.w,
                children: [
                  _AnswerChip(key: const Key('image-yes'), label: options.first, onTap: () => onImage(true)),
                  _AnswerChip(key: const Key('image-no'), label: options.last, onTap: () => onImage(false)),
                ],
              )
            : const SizedBox.shrink(),
      ImageContent(:final image, :final caption, :final placeholder) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (image != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(16.r),
              child: Image.network(
                image.url ?? image.thumbUrl,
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
      ),
    };
  }
}

/// Nút trả lời nhanh (viền xanh nhạt, giống chip lọc của app cũ).
class _AnswerChip extends StatelessWidget {
  const _AnswerChip({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    behavior: HitTestBehavior.opaque,
    child: Container(
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
      decoration: BoxDecoration(
        color: ColorName.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(20.r),
        border: Border.all(color: ColorName.primary.withValues(alpha: 0.5)),
      ),
      child: AppText(label, fontSize: 13, fontWeight: FontWeight.w500, textColor: ColorName.primary),
    ),
  );
}

/// Thẻ kết quả (app cũ: _EstimatorCard): tên + nhãn phiên bản, số to, 📍 vị trí + số khu vực, nút xem.
/// Số to là số vật liệu (AI không ra tiền; tiền có khi áp vào dự toán).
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
    return Container(
      key: Key(current ? 'result-current' : 'result-old'),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16.r),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.07), blurRadius: 8, offset: const Offset(0, 2))],
      ),
      padding: EdgeInsets.fromLTRB(16.w, 14.h, 16.w, 14.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Expanded(
                child: AppText(
                  'Vật liệu đề xuất',
                  textAlign: TextAlign.left,
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                  textColor: ColorName.black07,
                  maxLines: 1,
                ),
              ),
              SizedBox(width: 8.w),
              Container(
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
            ],
          ),
          SizedBox(height: 8.h),
          AppText(
            '${items.length} vật liệu',
            textAlign: TextAlign.left,
            fontWeight: FontWeight.w700,
            fontSize: 26,
            textColor: ColorName.black07,
            maxLines: 1,
          ),
          SizedBox(height: 6.h),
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
              AppText('${rooms.length} khu vực', textAlign: TextAlign.right, fontSize: 13, textColor: ColorName.gray55),
            ],
          ),
          if (dropped.isNotEmpty)
            AppText(
              'Đã bỏ ${dropped.length} gợi ý không có trong catalog.',
              fontSize: 12,
              textColor: Colors.orange.shade800,
              textAlign: TextAlign.left,
              padding: EdgeInsets.only(top: 6.h),
            ),
          SizedBox(height: 14.h),
          AppButton(
            key: const Key('proposal-review'),
            title: 'Xem danh sách',
            height: 44,
            style: const AppButtonStyle(backgroundColor: ColorName.primary, radius: 30),
            onPressed: onReview,
          ),
        ],
      ),
    );
  }
}

class _BotAvatar extends StatelessWidget {
  const _BotAvatar();

  @override
  Widget build(BuildContext context) => Container(
    width: 30.w,
    height: 30.w,
    decoration: BoxDecoration(color: ColorName.primary.withValues(alpha: 0.12), shape: BoxShape.circle),
    child: Icon(Icons.home_work_rounded, size: 16.sp, color: ColorName.primary),
  );
}

/// Đang trả lời (app cũ: biểu tượng + các dòng shimmer).
class _TypingIndicator extends StatelessWidget {
  const _TypingIndicator();

  @override
  Widget build(BuildContext context) {
    Widget line(double w) => Container(
      width: w,
      height: 12.h,
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6.r)),
    );
    return Padding(
      key: const Key('typing'),
      padding: EdgeInsets.only(bottom: 16.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const _BotAvatar(),
          SizedBox(height: 10.h),
          sh.Shimmer.fromColors(
            baseColor: const Color(0xFFEEEEEE),
            highlightColor: const Color(0xFFFAFAFA),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                line(0.65.sw),
                SizedBox(height: 8.h),
                line(0.50.sw),
                SizedBox(height: 8.h),
                Row(
                  children: [
                    line(0.28.sw),
                    SizedBox(width: 8.w),
                    line(0.20.sw),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────
// Ô nhập
// ─────────────────────────────────────────────────────────

class _InputBar extends StatelessWidget {
  const _InputBar({
    required this.controller,
    required this.busy,
    required this.onSend,
    required this.onAttach,
    this.location,
  });

  final TextEditingController controller;
  final bool busy;
  final String? location;
  final VoidCallback onSend;
  final VoidCallback onAttach;

  @override
  Widget build(BuildContext context) {
    final canSend = !busy && controller.text.trim().isNotEmpty;
    return Container(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: ColorName.whiteEE)),
      ),
      padding: EdgeInsets.symmetric(vertical: 8.h, horizontal: 12.w),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (location != null && location!.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(bottom: 8.h),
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
                    ),
                  ),
                ],
              ),
            ),
          Container(
            decoration: BoxDecoration(
              color: ColorName.grayF3,
              borderRadius: BorderRadius.circular(28.r),
              border: Border.all(color: ColorName.whiteEE),
            ),
            padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 4.h),
            child: Row(
              children: [
                AppCircleButton(
                  key: const Key('attach'),
                  onTap: busy ? null : onAttach,
                  icon: Icon(Icons.attach_file_rounded, size: 20.sp, color: ColorName.gray77),
                  backgroundColor: ColorName.grayE8,
                ),
                SizedBox(width: 4.w),
                Expanded(
                  child: TextField(
                    key: const Key('chat-input'),
                    controller: controller,
                    maxLines: 4,
                    minLines: 1,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => canSend ? onSend() : null,
                    style: TextStyle(fontSize: 14.sp, color: ColorName.black07, fontFamily: FontFamily.roboto),
                    decoration: InputDecoration(
                      hintText: 'Mô tả nhu cầu, tên vật liệu…',
                      hintStyle: TextStyle(fontSize: 14.sp, color: ColorName.grayAA, fontWeight: FontWeight.w400),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(vertical: 10.h, horizontal: 4.w),
                    ),
                  ),
                ),
                SizedBox(width: 4.w),
                AppCircleButton(
                  key: const Key('send'),
                  onTap: canSend ? onSend : null,
                  icon: Icon(Icons.arrow_upward_rounded, size: 18.sp, color: canSend ? Colors.white : ColorName.gray99),
                  backgroundColor: canSend ? ColorName.primary : ColorName.grayE8,
                ),
              ],
            ),
          ),
        ],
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
