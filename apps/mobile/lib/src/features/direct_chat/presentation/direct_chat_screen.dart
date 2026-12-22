import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/result/result.dart';
import '../../../core/session/session_cubit.dart';
import '../data/chat_socket.dart';
import '../data/direct_chat_repository.dart';
import '../domain/direct_chat.dart';
import 'chat_payment_card.dart';
import 'direct_chat_cubit.dart';

/// E7 [6]: mở cuộc chat từ danh bạ, dự án hoặc danh sách cuộc chat.
Future<void> openDirectChat(
  BuildContext context, {
  String? clientId,
  String? projectId,
  String? conversationId,
}) async {
  final repo = getIt<DirectChatRepository>();
  final result = clientId != null
      ? await repo.byClient(clientId)
      : projectId != null
      ? await repo.byProject(projectId)
      : await repo.get(conversationId!);
  if (!context.mounted) return;
  if (result case Err(:final error)) {
    context.toast(error.message);
    return;
  }
  final chat = (result as Ok<DirectChatSummary>).value;
  final uid = getIt<SessionCubit>().state.user!.uid;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => BlocProvider(
        create: (_) =>
            DirectChatCubit(repo, getIt<ChatRealtime>(), chat, uid)..open(),
        child: DirectChatScreen(chat: chat, uid: uid),
      ),
    ),
  );
}

class DirectChatScreen extends StatefulWidget {
  const DirectChatScreen({super.key, required this.chat, required this.uid});
  final DirectChatSummary chat;
  final String uid;
  @override
  State<DirectChatScreen> createState() => _DirectChatScreenState();
}

/// G4 [8]: chỉ giữ các tin thanh toán đang mở trong lần xem cuộc chat này.
class _DirectChatScreenState extends State<DirectChatScreen> {
  final _expandedPayments = <String>{};
  final _input = TextEditingController();
  final _scroll = ScrollController();
  int _newCount = 0;
  int _incomingCount = 0;

  /// G4 [8]: dùng id tin để trạng thái mở không đổi khi nhận tin mới hoặc cuộn xem lịch sử.
  Widget? _paymentCard(DirectMessage message) {
    final payment = message.payment;
    if (payment == null) return null;
    final expanded = _expandedPayments.contains(message.id);
    return ChatPaymentCard(
      key: ValueKey(message.id),
      payment: payment,
      expanded: expanded,
      onToggle: () => setState(() {
        if (expanded) {
          _expandedPayments.remove(message.id);
        } else {
          _expandedPayments.add(message.id);
        }
      }),
    );
  }

  @override
  void initState() {
    super.initState();
    _input.addListener(_changed);
    _scroll.addListener(_scrolled);
  }

  void _changed() {
    setState(() {});
    if (_input.text.isNotEmpty) context.read<DirectChatCubit>().typing();
  }

  void _scrolled() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 120) {
      context.read<DirectChatCubit>().older();
    }
    if (_scroll.offset < 80 && _newCount != 0) setState(() => _newCount = 0);
  }

  void _bottom() {
    if (_scroll.hasClients) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
    setState(() => _newCount = 0);
  }

  void _send() {
    final text = _input.text;
    if (text.trim().isEmpty) return;
    if (text.trim().length > 4000) {
      context.toast('Tin tối đa 4000 ký tự');
      return;
    }
    _input.clear();
    context.read<DirectChatCubit>().send(text: text);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _bottom();
    });
  }

  Future<void> _attach() async {
    final camera = await AppBottomSheet.show<bool>(
      context,
      builder: (ctx) => AppBottomSheet(
        title: 'Thêm ảnh',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Ảnh từ thư viện'),
              onTap: () => Navigator.pop(ctx, false),
            ),
            if (!kIsWeb)
              ListTile(
                leading: const Icon(Icons.camera_alt_outlined),
                title: const Text('Chụp ảnh'),
                onTap: () => Navigator.pop(ctx, true),
              ),
          ],
        ),
      ),
    );
    if (camera == null || !mounted) return;
    final picker = ImagePicker();
    final picked = camera
        ? [?await picker.pickImage(source: ImageSource.camera)]
        : await picker.pickMultiImage(limit: 10);
    if (!mounted) return;
    final files = <(Uint8List, String)>[];
    for (final f in picked) {
      final bytes = await f.readAsBytes();
      if (bytes.length > 10 * 1024 * 1024) {
        if (mounted) context.toast('Mỗi ảnh tối đa 10 MB');
        continue;
      }
      files.add((bytes, f.name));
    }
    if (!mounted || files.isEmpty) return;
    if (_input.text.trim().length > 4000) {
      context.toast('Tin tối đa 4000 ký tự');
      return;
    }
    context.read<DirectChatCubit>().send(text: _input.text, files: files);
    _input.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _bottom();
    });
  }

  @override
  void dispose() {
    _input.removeListener(_changed);
    _input.dispose();
    _scroll.removeListener(_scrolled);
    _scroll.dispose();
    super.dispose();
  }

  bool _same(DirectMessage a, DirectMessage b) =>
      a.senderUid == b.senderUid &&
      a.createdAt.difference(b.createdAt).inSeconds.abs() <= 300 &&
      a.createdAt.toLocal().day == b.createdAt.toLocal().day &&
      a.createdAt.toLocal().month == b.createdAt.toLocal().month &&
      a.createdAt.toLocal().year == b.createdAt.toLocal().year;

  Future<void> _images(DirectMessage m, int index) async {
    final repo = getIt<DirectChatRepository>();
    final urls = <String>[];
    for (final a in m.attachments) {
      final r = await repo.imageUrl(a.id);
      if (r is Ok<String>) {
        urls.add(r.value);
      } else if (a.thumbUrl != null) {
        urls.add(a.thumbUrl!);
      }
    }
    if (mounted && urls.isNotEmpty && index < urls.length) {
      await ChatImageViewer.open(context, urls, index);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    appBar: AppPageHeader(
      titleWidget: Row(
        children: [
          ChatAvatar.initial(widget.chat.name, size: 36),
          SizedBox(width: 10.w),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppText(
                  widget.chat.name,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  textAlign: TextAlign.left,
                  maxLines: 1,
                ),
                AppText(
                  // Thợ xem: SĐT khách; khách xem: tên các dự án chung với thợ.
                  widget.uid == widget.chat.contractorId || widget.chat.projects.isEmpty
                      ? displayPhone(widget.chat.phone)
                      : widget.chat.projects.map((p) => p.$2).join(' · '),
                  fontSize: 12,
                  textColor: ColorName.gray77,
                  textAlign: TextAlign.left,
                  maxLines: 1,
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        if (widget.chat.phone?.isNotEmpty == true)
          AppCircleButton(
            icon: const Icon(Icons.call_outlined, color: ColorName.primary),
            onTap: () =>
                launchUrl(Uri(scheme: 'tel', path: widget.chat.phone!)),
          ),
      ],
    ),
    body: Column(
      children: [
        if (!widget.chat.hasAccount)
          Container(
            width: double.infinity,
            color: Colors.orange.shade50,
            padding: EdgeInsets.all(10.w),
            child: Text(
              'Khách chưa vào app. Tin nhắn sẽ hiện khi khách đăng nhập và nhận lời mời.',
              style: TextStyle(color: Colors.orange.shade800, fontSize: 12.sp),
            ),
          ),
        Expanded(
          child: BlocConsumer<DirectChatCubit, DirectChatState>(
            listener: (_, s) {
              if (s.error != null) context.toast(s.error!);
              final count = s.messages
                  .where((m) => m.senderUid != widget.uid)
                  .length;
              if (_scroll.hasClients &&
                  _scroll.offset > 120 &&
                  count > _incomingCount) {
                setState(() => _newCount += count - _incomingCount);
              }
              _incomingCount = count;
            },
            builder: (ctx, s) {
              if (s.loading) {
                return const Center(child: CircularProgressIndicator());
              }
              if (s.error != null && s.messages.isEmpty) {
                return ErrorState(
                  message: s.error!,
                  onRetry: ctx.read<DirectChatCubit>().load,
                );
              }
              if (s.messages.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ChatAvatar.initial(widget.chat.name, size: 64),
                      SizedBox(height: 16.h),
                      AppText(
                        'Bắt đầu trò chuyện với ${widget.chat.name}',
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                      AppText(
                        'Tin nhắn được lưu lại, cả hai bên đều xem được.',
                        fontSize: 13,
                        textColor: ColorName.gray77,
                      ),
                    ],
                  ),
                );
              }
              final messages = s.messages;
              final lastRead = messages
                  .where(
                    (m) =>
                        m.senderUid == widget.uid &&
                        m.seq != null &&
                        m.seq! <= s.peerRead,
                  )
                  .lastOrNull;
              return Stack(
                children: [
                  ListView.builder(
                    controller: _scroll,
                    reverse: true,
                    padding: EdgeInsets.symmetric(
                      horizontal: 16.w,
                      vertical: 12.h,
                    ),
                    itemCount:
                        messages.length +
                        (s.typing ? 1 : 0) +
                        (s.loadingOlder ? 1 : 0),
                    itemBuilder: (_, index) {
                      if (s.typing && index == 0) {
                        return const Align(
                          alignment: Alignment.centerLeft,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ChatDotsTyping(),
                              SizedBox(width: 6),
                              Text('Đang gõ…'),
                            ],
                          ),
                        );
                      }
                      final i =
                          messages.length - 1 - (index - (s.typing ? 1 : 0));
                      if (i < 0) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final m = messages[i], mine = m.senderUid == widget.uid;
                      final previous = i > 0 ? messages[i - 1] : null;
                      final next = i + 1 < messages.length
                          ? messages[i + 1]
                          : null;
                      final end = next == null || !_same(m, next);
                      final day =
                          previous == null ||
                          previous.createdAt.toLocal().year !=
                              m.createdAt.toLocal().year ||
                          previous.createdAt.toLocal().month !=
                              m.createdAt.toLocal().month ||
                          previous.createdAt.toLocal().day !=
                              m.createdAt.toLocal().day;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (day)
                            Padding(
                              padding: EdgeInsets.symmetric(vertical: 8.h),
                              child: ChatDateDivider(m.createdAt),
                            ),
                          _paymentCard(m) ?? Padding(
                            padding: EdgeInsets.only(
                              top: previous != null && _same(previous, m)
                                  ? 2.h
                                  : 12.h,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              mainAxisAlignment: mine
                                  ? MainAxisAlignment.end
                                  : MainAxisAlignment.start,
                              children: [
                                if (!mine) ...[
                                  end
                                      ? ChatAvatar.initial(
                                          widget.chat.name,
                                          size: 28,
                                        )
                                      : SizedBox(width: 28.w),
                                  SizedBox(width: 6.w),
                                ],
                                Flexible(
                                  child: Column(
                                    crossAxisAlignment: mine
                                        ? CrossAxisAlignment.end
                                        : CrossAxisAlignment.start,
                                    children: [
                                      if (m.attachments.isNotEmpty ||
                                          m.files.isNotEmpty)
                                        ChatImageGrid(
                                          images: [
                                            for (final a in m.attachments)
                                              ChatImageItem(
                                                url: a.thumbUrl,
                                                width: a.width,
                                                height: a.height,
                                              ),
                                            for (final f in m.files)
                                              ChatImageItem(
                                                bytes: f.$1,
                                                progress: m.progress,
                                              ),
                                          ],
                                          onTap: (i) => _images(m, i),
                                        ),
                                      if (m.text?.isNotEmpty == true)
                                        GestureDetector(
                                          onLongPress: () =>
                                              showModalBottomSheet<void>(
                                                context: context,
                                                builder: (_) => ListTile(
                                                  title: const Text('Sao chép'),
                                                  onTap: () {
                                                    Clipboard.setData(
                                                      ClipboardData(
                                                        text: m.text!,
                                                      ),
                                                    );
                                                    Navigator.pop(context);
                                                  },
                                                ),
                                              ),
                                          child: ChatBubble(
                                            mine: mine,
                                            tail: end,
                                            child: Text(m.text!),
                                          ),
                                        ),
                                      if (end ||
                                          m.state ==
                                              DirectSendState.failed) ...[
                                        if (m.state == DirectSendState.failed)
                                          TextButton(
                                            onPressed: () => ctx
                                                .read<DirectChatCubit>()
                                                .retry(m),
                                            child: const Text(
                                              'Gửi lỗi · Chạm để gửi lại',
                                            ),
                                          ),
                                        if (mine)
                                          ChatMessageStatus(
                                            state: switch (m.state) {
                                              DirectSendState.sending =>
                                                ChatSendState.sending,
                                              DirectSendState.sent =>
                                                ChatSendState.sent,
                                              DirectSendState.failed =>
                                                ChatSendState.failed,
                                            },
                                            time: m.createdAt,
                                          )
                                        else
                                          Text(
                                            chatClock(m.createdAt),
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: ColorName.gray99,
                                            ),
                                          ),
                                        if (mine && m == lastRead)
                                          const Text(
                                            'Đã xem',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: ColorName.gray99,
                                            ),
                                          ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  if (_newCount > 0)
                    Positioned(
                      right: 12,
                      bottom: 12,
                      child: Badge.count(
                        count: _newCount,
                        child: FloatingActionButton.small(
                          onPressed: _bottom,
                          child: const Icon(Icons.arrow_downward),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        ChatInputBar(
          controller: _input,
          busy: false,
          onSend: _send,
          onAttach: _attach,
        ),
      ],
    ),
  );
}
