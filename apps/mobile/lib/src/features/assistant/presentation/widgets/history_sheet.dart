part of '../assistant_chat_screen.dart';

/// Lịch sử chat AI của dự án (gateway lưu mọi cuộc): mở lại cuộc cũ hoặc bắt đầu cuộc mới.
/// Trả về id cuộc được chọn, hoặc [newChat].
class HistorySheet extends StatelessWidget {
  const HistorySheet({super.key, required this.conversations, this.currentId});

  final List<Conversation> conversations;
  final String? currentId;

  static const newChat = '__new__';

  static Future<String?> show(BuildContext context, {required List<Conversation> conversations, String? currentId}) =>
      AppBottomSheet.show<String>(
        context,
        builder: (_) => HistorySheet(conversations: conversations, currentId: currentId),
      );

  @override
  Widget build(BuildContext context) => AppBottomSheet(
    title: 'Lịch sử trò chuyện',
    trailing: AppCircleButton(
      key: const Key('history-new'),
      icon: Icon(Icons.add, size: 18.sp, color: Colors.white),
      backgroundColor: ColorName.primary,
      padding: 9.w,
      onTap: () => Navigator.pop(context, newChat),
    ),
    child: conversations.isEmpty
        ? AppText('Chưa có cuộc trò chuyện nào.', textColor: ColorName.gray77, padding: EdgeInsets.all(24.w))
        : ListView.separated(
            shrinkWrap: true,
            itemCount: conversations.length,
            separatorBuilder: (_, _) => Divider(height: 1, color: ColorName.grayF3, indent: 56.w),
            itemBuilder: (_, i) {
              final c = conversations[i];
              final selected = c.id == currentId;
              final materials = c.proposal.length;
              return InkWell(
                key: Key('history-${c.id}'),
                onTap: () => Navigator.pop(context, c.id),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 14.h),
                  child: Row(
                    children: [
                      Icon(
                        c.finalized ? Icons.check_circle_outline : Icons.chat_bubble_outline_rounded,
                        color: c.finalized ? Colors.green : ColorName.primary,
                        size: 22.w,
                      ),
                      SizedBox(width: 16.w),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AppText(
                              c.title ?? c.firstUserText ?? 'Cuộc trò chuyện',
                              fontSize: 15,
                              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                              textColor: ColorName.black33,
                              textAlign: TextAlign.left,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            SizedBox(height: 4.h),
                            AppText(
                              [
                                (c.updatedAt ?? c.createdAt).localized,
                                '${c.messages.length} tin',
                                if (materials > 0) '$materials vật liệu',
                                if (c.finalized) 'đã gửi khách',
                              ].join(' · '),
                              fontSize: 12,
                              textColor: ColorName.gray99,
                              textAlign: TextAlign.left,
                            ),
                          ],
                        ),
                      ),
                      if (selected) Icon(Icons.check, color: Colors.green, size: 20.w),
                    ],
                  ),
                ),
              );
            },
          ),
  );
}
