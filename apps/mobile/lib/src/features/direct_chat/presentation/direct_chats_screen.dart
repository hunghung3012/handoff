import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../data/direct_chat_repository.dart';
import '../domain/direct_chat.dart';
import 'chat_unread_cubit.dart';
import 'direct_chat_screen.dart';

/// E7 [7]: danh sách thợ và các dự án chung của khách.
class DirectChatsScreen extends StatefulWidget {
  const DirectChatsScreen({super.key});
  @override
  State<DirectChatsScreen> createState() => _DirectChatsScreenState();
}

class _DirectChatsScreenState extends State<DirectChatsScreen> {
  late final _unread = getIt<ChatUnreadCubit>();
  late final _loader = AsyncLoader<List<DirectChatSummary>>(
    getIt<DirectChatRepository>().list,
    label: 'Tải tin nhắn',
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

  String _time(DateTime? date) {
    if (date == null) return '';
    final d = date.toLocal(), now = DateTime.now();
    final days = DateTime(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime(d.year, d.month, d.day)).inDays;
    String two(int n) => n.toString().padLeft(2, '0');
    return days == 0
        ? '${two(d.hour)}:${two(d.minute)}'
        : days == 1
        ? 'Hôm qua'
        : '${two(d.day)}/${two(d.month)}';
  }

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    child: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(16.w, 12.h, 16.w, 8.h),
            child: const Align(
              alignment: Alignment.centerLeft,
              child: AppText(
                'Tin nhắn',
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          Expanded(
            child: BlocBuilder<ChatUnreadCubit, ChatUnreadState>(
              bloc: _unread,
              builder: (_, state) => AsyncView<List<DirectChatSummary>>(
                loader: _loader,
                skeleton: const SkeletonList.tiles(),
                isEmpty: (items) => state.chats.isEmpty && items.isEmpty,
                empty: Padding(
                  padding: EdgeInsets.only(top: 80.h),
                  child: Column(
                    children: [
                      Container(
                        width: 120.w,
                        height: 120.w,
                        decoration: BoxDecoration(
                          color: ColorName.grayF3,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.chat_bubble_outline,
                          size: 60.sp,
                          color: ColorName.gray99,
                        ),
                      ),
                      SizedBox(height: 24.h),
                      const AppText(
                        'Chưa có tin nhắn',
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                      const AppText(
                        'Thợ của bạn sẽ nhắn ở đây sau khi bạn nhận lời mời.',
                        fontSize: 13,
                        textColor: ColorName.gray77,
                      ),
                    ],
                  ),
                ),
                builder: (context, items) {
                  final chats = state.chats.isEmpty
                      ? items
                      : state.chats.values.toList();
                  return ListView.separated(
                    itemCount: chats.length,
                    separatorBuilder: (_, _) =>
                        const Divider(height: 1, indent: 76),
                    itemBuilder: (_, i) {
                      final c = chats[i];
                      return InkWell(
                        key: Key('direct-chat-${c.id}'),
                        onTap: () =>
                            openDirectChat(context, conversationId: c.id),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 16.w,
                            vertical: 12.h,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ChatAvatar.initial(c.name, size: 48),
                              SizedBox(width: 12.w),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: AppText(
                                            c.name,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                            textAlign: TextAlign.left,
                                            maxLines: 1,
                                          ),
                                        ),
                                        AppText(
                                          _time(c.lastAt),
                                          fontSize: 12,
                                          textColor: ColorName.gray99,
                                        ),
                                      ],
                                    ),
                                    if (c.projects.isNotEmpty)
                                      Row(
                                        children: [
                                          Icon(
                                            Icons.home_outlined,
                                            size: 12.sp,
                                            color: ColorName.primary,
                                          ),
                                          SizedBox(width: 4.w),
                                          Expanded(
                                            child: AppText(
                                              c.projects
                                                  .map((p) => p.$2)
                                                  .join(' · '),
                                              fontSize: 12,
                                              textColor: ColorName.primary,
                                              textAlign: TextAlign.left,
                                              maxLines: 1,
                                            ),
                                          ),
                                        ],
                                      ),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: AppText(
                                            c.preview ?? '',
                                            fontSize: 13,
                                            textAlign: TextAlign.left,
                                            maxLines: 1,
                                            fontWeight: c.unread > 0
                                                ? FontWeight.w700
                                                : FontWeight.w400,
                                            textColor: c.unread > 0
                                                ? ColorName.black07
                                                : ColorName.gray77,
                                          ),
                                        ),
                                        if (c.unread > 0)
                                          Badge.count(
                                            count: c.unread,
                                            backgroundColor: ColorName.primary,
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
