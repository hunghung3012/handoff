import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pull_down_button/pull_down_button.dart';
import 'package:shimmer/shimmer.dart' as sh;

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../../../core/maps/maps.dart';
import '../../direct_chat/presentation/chat_unread_cubit.dart';
import '../../direct_chat/presentation/direct_chat_screen.dart';
import '../../direct_chat/domain/direct_chat.dart';
import '../data/clients_repository.dart';
import '../domain/client.dart';

/// Tab Khách hàng (chép client_tab của app cũ): tiêu đề + "+ Mới", thẻ khách (chữ cái đầu, tên + nhãn, SĐT, email,
/// địa chỉ, ⋮ Sửa / Xoá), khung chờ shimmer, sheet thêm / sửa. Tên khách tự đặt (nếu khác) hiện kèm.
class ClientsScreen extends StatefulWidget {
  const ClientsScreen({super.key, this.repo});
  final ClientsRepository? repo;

  @override
  State<ClientsScreen> createState() => _ClientsScreenState();
}

class _ClientsScreenState extends State<ClientsScreen> {
  late final _repo = widget.repo ?? getIt<ClientsRepository>();
  late final _loader = AsyncLoader<List<Client>>(
    _repo.list,
    cacheKey: 'clients',
    cache: getIt.isRegistered<SwrCache>() ? getIt<SwrCache>() : null,
    tasks: getIt.isRegistered<BackgroundTasks>() ? getIt<BackgroundTasks>() : null,
    label: 'Tải khách hàng',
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

  Future<void> _edit([Client? c]) async {
    final saved = await ClientSheet.show(context, repo: _repo, client: c);
    if (saved != null) await _loader.load();
  }

  Future<void> _delete(Client c) async {
    var ok = false;
    await showDialog<void>(
      context: context,
      builder: (_) => AppCupertinoAlertDialog(
        title: 'Xoá khách hàng?',
        content: 'Xoá "${c.name}" khỏi danh bạ. Khách đang có dự án thì không xoá được.',
        titleColor: Colors.red,
        submitButtonTitle: 'Xoá',
        onSubmit: () => ok = true,
      ),
    );
    if (!ok) return;
    final r = await _repo.delete(c.id);
    if (!mounted) return;
    r.when(ok: (_) => _loader.load(), err: (e) => context.toast(e.message));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(UIConst.horizontalPadding.w, 12.h, UIConst.horizontalPadding.w, 8.h),
            child: Row(
              children: [
                const Expanded(
                  child: AppText(
                    'Khách hàng',
                    textColor: Color(0xFF1E293B),
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    textAlign: TextAlign.left,
                  ),
                ),
                AppButton(
                  key: const Key('new-client'),
                  title: '+ Mới',
                  height: 36,
                  width: 80,
                  style: const AppButtonStyle(backgroundColor: ColorName.primary, textColor: Colors.white),
                  onPressed: _edit,
                ),
              ],
            ),
          ),
          Expanded(
            child: AsyncView<List<Client>>(
              loader: _loader,
              skeleton: ListView.builder(
                padding: EdgeInsets.all(16.r),
                itemCount: 5,
                itemBuilder: (_, _) => const _ClientShimmerCard(),
              ),
              isEmpty: (v) => v.isEmpty,
              empty: Padding(
                padding: EdgeInsets.only(top: 80.h),
                child: Column(
                  children: [
                    Container(
                      width: 120.w,
                      height: 120.w,
                      decoration: BoxDecoration(color: Colors.grey.shade100, shape: BoxShape.circle),
                      child: Icon(Icons.people_outline, size: 60.sp, color: Colors.grey.shade400),
                    ),
                    SizedBox(height: 24.h),
                    const AppText('Chưa có khách hàng', fontSize: 18, fontWeight: FontWeight.bold),
                    AppText(
                      'Thêm khách để tạo dự án và gửi lời mời.',
                      textColor: ColorName.gray77,
                      padding: EdgeInsets.only(top: 8.h),
                    ),
                  ],
                ),
              ),
              builder: (_, items) => BlocBuilder<ChatUnreadCubit, ChatUnreadState>(
                bloc: getIt<ChatUnreadCubit>(),
                builder: (context, state) => ListView(
                  padding: EdgeInsets.all(16.r),
                  children: [
                    for (final c in items)
                      ClientCard(
                        client: c,
                        chat: state.chats.values.where((x) => x.clientId == c.id).firstOrNull,
                        onTap: () => openDirectChat(context, clientId: c.id),
                        onEdit: () => _edit(c),
                        onDelete: () => _delete(c),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Thẻ khách (app cũ: ClientCard).
class ClientCard extends StatelessWidget {
  const ClientCard({super.key, required this.client, this.chat, this.onTap, this.onEdit, this.onDelete});
  final Client client;
  final DirectChatSummary? chat;
  final VoidCallback? onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final c = client;
    final address = c.address ?? c.selfAddress;
    return GestureDetector(
      key: Key('client-${c.id}'),
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        margin: EdgeInsets.only(bottom: 12.h),
        padding: EdgeInsets.all(16.r),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16.r),
          border: Border.all(color: Colors.grey.shade100),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, 2)),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44.w,
              height: 44.w,
              decoration: BoxDecoration(color: Colors.grey.shade100, shape: BoxShape.circle),
              child: Center(
                child: AppText(
                  c.name.isNotEmpty ? c.name.characters.first.toUpperCase() : '?',
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  textColor: Colors.grey.shade500,
                ),
              ),
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: AppText(
                          c.name,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          textAlign: TextAlign.left,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      SizedBox(width: 8.w),
                      Container(
                        padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 2.h),
                        decoration: BoxDecoration(
                          color: c.hasAccount ? Colors.green.shade50 : Colors.grey.shade100,
                          borderRadius: BorderRadius.circular(10.r),
                          border: Border.all(color: c.hasAccount ? Colors.green.shade200 : Colors.grey.shade300),
                        ),
                        child: AppText(
                          c.hasAccount ? 'Đã có app' : 'Khách',
                          fontSize: 10,
                          textColor: c.hasAccount ? Colors.green.shade700 : Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                  if (c.differentSelfName != null)
                    AppText(
                      'Khách tự đặt: ${c.differentSelfName}',
                      fontSize: 12,
                      textColor: ColorName.primary,
                      textAlign: TextAlign.left,
                      padding: EdgeInsets.only(top: 2.h),
                    ),
                  if ((c.phone ?? '').isNotEmpty)
                    AppText(
                      displayPhone(c.phone),
                      fontSize: 14,
                      textColor: Colors.grey.shade600,
                      textAlign: TextAlign.left,
                      padding: EdgeInsets.only(top: 4.h),
                    ),
                  if ((c.email ?? '').isNotEmpty)
                    AppText(
                      c.email,
                      fontSize: 12,
                      textColor: Colors.grey.shade500,
                      textAlign: TextAlign.left,
                      padding: EdgeInsets.only(top: 2.h),
                    ),
                  if ((address ?? '').isNotEmpty)
                    AppText(
                      address,
                      fontSize: 12,
                      textColor: Colors.grey.shade500,
                      textAlign: TextAlign.left,
                      maxLines: 1,
                      padding: EdgeInsets.only(top: 2.h),
                    ),
                  if (chat?.preview?.isNotEmpty == true)
                    AppText(chat!.preview, fontSize: 13, textAlign: TextAlign.left,
                      padding: EdgeInsets.only(top: 6.h), maxLines: 1, overflow: TextOverflow.ellipsis,
                      fontWeight: chat!.unread > 0 ? FontWeight.w700 : FontWeight.w400,
                      textColor: chat!.unread > 0 ? ColorName.black07 : ColorName.gray77),
                ],
              ),
            ),
            if ((chat?.unread ?? 0) > 0)
              Badge.count(count: chat!.unread, maxCount: 9, backgroundColor: ColorName.primary),
            PullDownButton(
              itemBuilder: (_) => [
                PullDownMenuItem(onTap: onEdit, title: 'Sửa', icon: CupertinoIcons.pencil),
                PullDownMenuItem(onTap: onDelete, title: 'Xoá', isDestructive: true, icon: CupertinoIcons.delete),
              ],
              buttonBuilder: (_, show) => GestureDetector(
                key: Key('client-menu-${c.id}'),
                onTap: show,
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: EdgeInsets.all(4.r),
                  child: Icon(Icons.more_vert, size: 20.sp, color: Colors.black),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sheet thêm / sửa khách (app cũ: _ClientBottomSheet). Trả về khách đã lưu.
class ClientSheet extends StatefulWidget {
  const ClientSheet({super.key, required this.repo, this.client});
  final ClientsRepository repo;
  final Client? client;

  static Future<Client?> show(BuildContext context, {required ClientsRepository repo, Client? client}) =>
      AppBottomSheet.show<Client>(
        context,
        builder: (_) => ClientSheet(repo: repo, client: client),
      );

  @override
  State<ClientSheet> createState() => _ClientSheetState();
}

class _ClientSheetState extends State<ClientSheet> {
  late final _name = TextEditingController(text: widget.client?.name);
  late final _phone = TextEditingController(text: displayPhone(widget.client?.phone));
  late final _email = TextEditingController(text: widget.client?.email);
  late final _address = TextEditingController(text: widget.client?.address);
  late final _note = TextEditingController(text: widget.client?.note);
  bool _saving = false;
  String? _error;

  bool get _editing => widget.client != null;

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _address, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickAddress() async {
    final p = await pickLocation(context, title: 'Địa chỉ khách');
    if (p != null) setState(() => _address.text = p.addressText);
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) return setState(() => _error = 'Nhập tên khách');
    if (_phone.text.trim().isEmpty && _email.text.trim().isEmpty) {
      return setState(() => _error = 'Cần SĐT hoặc email để gửi lời mời');
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final r = _editing
        ? await widget.repo.update(
            widget.client!.id,
            name: name,
            phone: _phone.text.trim(),
            email: _email.text.trim(),
            address: _address.text.trim(),
            note: _note.text.trim(),
          )
        : await widget.repo.create(
            name: name,
            phone: _phone.text.trim(),
            email: _email.text.trim(),
            address: _address.text.trim(),
            note: _note.text.trim(),
          );
    if (!mounted) return;
    r.when(
      ok: (c) => Navigator.pop(context, c),
      err: (e) => setState(() {
        _saving = false;
        _error = e.message;
      }),
    );
  }

  Widget _field(
    TextEditingController c,
    String hint, {
    TextInputType? type,
    Key? key,
    Widget? suffix,
    VoidCallback? onSuffix,
    int maxLines = 1,
  }) => Padding(
    padding: EdgeInsets.only(bottom: 16.h),
    child: AppTextField(
      key: key,
      controller: c,
      hintText: hint,
      keyboardType: type,
      maxLines: maxLines,
      borderRadius: BorderRadius.circular(8.r),
      borderColor: Colors.grey.shade300,
      suffix: suffix,
      onSuffixPressed: onSuffix,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final linked = widget.client?.hasAccount ?? false;
    return AppBottomSheet(
      title: _editing ? 'Sửa khách hàng' : 'Khách hàng mới',
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 8.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.client?.differentSelfName != null)
              AppText(
                'Khách tự đặt tên: ${widget.client!.differentSelfName}',
                fontSize: 13,
                textColor: ColorName.primary,
                padding: EdgeInsets.only(bottom: 12.h),
              ),
            _field(_name, 'Tên gọi (vd. Anh Nam chung cư)', key: const Key('client-name')),
            _field(_phone, 'Số điện thoại', type: TextInputType.phone, key: const Key('client-phone')),
            _field(_email, 'Email', type: TextInputType.emailAddress, key: const Key('client-email')),
            if (linked)
              AppText(
                'Khách đã vào app: đổi SĐT / email chỉ đổi danh bạ, không đổi người đang ở trong dự án.',
                fontSize: 12,
                textColor: Colors.orange.shade800,
                textAlign: TextAlign.left,
                maxLines: 3,
                padding: EdgeInsets.only(bottom: 12.h),
              ),
            _field(
              _address,
              'Địa chỉ',
              key: const Key('client-address'),
              suffix: Padding(
                padding: EdgeInsets.only(right: 8.w),
                child: Icon(Icons.location_on_outlined, color: ColorName.gray99, size: 20.sp),
              ),
              onSuffix: _pickAddress,
            ),
            _field(_note, 'Ghi chú', key: const Key('client-note'), maxLines: 3),
            if (_error != null)
              AppText(
                _error,
                textColor: Colors.red,
                fontSize: 13,
                maxLines: 3,
                padding: EdgeInsets.only(bottom: 12.h),
              ),
            SizedBox(height: 8.h),
            AppButton(
              key: const Key('client-save'),
              title: _editing ? 'Lưu thay đổi' : 'Tạo khách hàng',
              width: double.infinity,
              isLoading: _saving,
              onPressed: _saving ? null : _save,
            ),
          ],
        ),
      ),
    );
  }
}

/// Khung chờ thẻ khách (app cũ: ClientShimmerCard).
class _ClientShimmerCard extends StatelessWidget {
  const _ClientShimmerCard();

  @override
  Widget build(BuildContext context) => Container(
    margin: EdgeInsets.only(bottom: 12.h),
    padding: EdgeInsets.all(16.r),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16.r),
      border: Border.all(color: Colors.grey.shade100),
    ),
    child: sh.Shimmer.fromColors(
      baseColor: ColorName.grayF3,
      highlightColor: ColorName.grayE8,
      child: Row(
        children: [
          ShimmerBox(height: 44.w, width: 44.w, isCircle: true),
          SizedBox(width: 12.w),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ShimmerBox(height: 16.h, width: 140.w),
              SizedBox(height: 8.h),
              ShimmerBox(height: 12.h, width: 100.w),
              SizedBox(height: 6.h),
              ShimmerBox(height: 12.h, width: 180.w),
            ],
          ),
        ],
      ),
    ),
  );
}
