import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../common/common.dart';
import '../../../core/di/injector.dart';
import '../data/clients_repository.dart';
import '../domain/client.dart';

/// Chọn khách (chép từ client_selection_bottom_sheet của app cũ): ô tìm + danh sách thẻ chữ cái đầu.
/// Trả về [Client] đã chọn qua Navigator.pop.
class ClientSelectionSheet extends StatefulWidget {
  const ClientSelectionSheet({super.key, this.repo});

  final ClientsRepository? repo;

  static Future<Client?> show(BuildContext context, {ClientsRepository? repo}) =>
      AppBottomSheet.show<Client>(context, builder: (_) => ClientSelectionSheet(repo: repo));

  @override
  State<ClientSelectionSheet> createState() => _ClientSelectionSheetState();
}

class _ClientSelectionSheetState extends State<ClientSelectionSheet> {
  final _search = TextEditingController();
  List<Client>? _all;
  String? _error;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    (widget.repo ?? getIt<ClientsRepository>()).list().then((r) {
      if (!mounted) return;
      setState(() => r.when(ok: (v) => _all = v, err: (e) => _error = e.message));
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<Client> get _filtered {
    final q = _search.text.trim().toLowerCase();
    final all = _all ?? const <Client>[];
    if (q.isEmpty) return all;
    return [
      for (final c in all)
        if (c.name.toLowerCase().contains(q) || (c.phone ?? '').contains(q) || (c.email ?? '').contains(q)) c,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final clients = _filtered;
    return AppBottomSheet(
      title: 'Chọn khách hàng',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(16.w, 16.h, 16.w, 8.h),
            child: AppTextField(
              controller: _search,
              hintText: 'Tìm theo tên, SĐT, email',
              prefixIcon: Padding(
                padding: const EdgeInsets.only(left: 16),
                child: Icon(Icons.search, color: Colors.grey, size: 20.w),
              ),
              borderRadius: BorderRadius.circular(12.r),
            ),
          ),
          if (_all == null && _error == null)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 40.h),
              child: const Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            AppText(_error, textColor: Colors.red, padding: EdgeInsets.all(24.w), maxLines: 3)
          else if (clients.isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 30.h),
              child: Column(
                children: [
                  Icon(Icons.person_off_outlined, size: 48.w, color: Colors.grey),
                  SizedBox(height: 12.h),
                  AppText(
                    _all!.isEmpty ? 'Chưa có khách. Thêm ở tab Khách hàng.' : 'Không tìm thấy khách',
                    textColor: Colors.grey,
                  ),
                ],
              ),
            )
          else
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: clients.length,
                padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
                separatorBuilder: (_, _) => SizedBox(height: 12.h),
                itemBuilder: (context, i) => _ClientRow(client: clients[i]),
              ),
            ),
        ],
      ),
    );
  }
}

class _ClientRow extends StatelessWidget {
  const _ClientRow({required this.client});
  final Client client;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => Navigator.pop(context, client),
    child: Container(
      padding: EdgeInsets.all(16.r),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Row(
        children: [
          Container(
            width: 40.w,
            height: 40.w,
            decoration: BoxDecoration(color: ColorName.primary.withValues(alpha: 0.1), shape: BoxShape.circle),
            child: Center(
              child: AppText(
                client.name.isNotEmpty ? client.name.characters.first.toUpperCase() : '?',
                textColor: ColorName.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppText(client.name, fontWeight: FontWeight.bold, fontSize: 15, textAlign: TextAlign.left),
                if (client.phone?.isNotEmpty == true) AppText(client.phone, fontSize: 12, textColor: Colors.grey),
                if (client.email?.isNotEmpty == true) AppText(client.email, fontSize: 12, textColor: Colors.grey),
              ],
            ),
          ),
          const Icon(Icons.arrow_forward_ios_rounded, size: 16, color: Colors.grey),
        ],
      ),
    ),
  );
}
