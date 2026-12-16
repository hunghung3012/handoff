part of '../projects_screen.dart';

/// + Mới: tạo dự án (B1) trong sheet kiểu app cũ. Chọn khách (sheet chọn khách của app cũ), tên, vị trí
/// (bản đồ / GPS). Tạo xong gateway tự gửi lời mời cho khách. Trả về dự án vừa tạo.
class NewProjectSheet extends StatefulWidget {
  const NewProjectSheet({super.key, required this.repo});
  final ProjectsRepository repo;

  static Future<Project?> show(BuildContext context, {required ProjectsRepository repo}) =>
      AppBottomSheet.show<Project>(context, builder: (_) => NewProjectSheet(repo: repo));

  @override
  State<NewProjectSheet> createState() => _NewProjectSheetState();
}

class _NewProjectSheetState extends State<NewProjectSheet> {
  final _name = TextEditingController();
  final _address = TextEditingController();
  Client? _client;
  Place? _place;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _pickClient() async {
    final c = await ClientSelectionSheet.show(context);
    if (c != null) setState(() => _client = c);
  }

  Future<void> _pickPlace(bool gps) async {
    final p = await pickLocation(context, initial: _place, startWithGps: gps, title: 'Vị trí công trình');
    if (p == null) return;
    setState(() {
      _place = p;
      _address.text = p.addressText;
    });
  }

  Future<void> _submit() async {
    final name = _name.text.trim(), address = _address.text.trim();
    if (_client == null || name.isEmpty || address.isEmpty) {
      setState(() => _error = 'Chọn khách, nhập tên dự án và địa chỉ.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final r = await widget.repo.create(clientId: _client!.id, name: name, address: address, location: _place);
    if (!mounted) return;
    r.when(
      ok: (p) => Navigator.pop(context, p),
      err: (e) => setState(() {
        _saving = false;
        _error = e.message;
      }),
    );
  }

  Widget _label(String text) => AppText(
    text,
    fontSize: 13,
    fontWeight: FontWeight.w600,
    textColor: ColorName.gray55,
    padding: EdgeInsets.only(bottom: 6.h, top: 14.h),
  );

  @override
  Widget build(BuildContext context) => AppBottomSheet(
    title: 'Dự án mới',
    child: SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: 16.w),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _label('Khách hàng'),
          GestureDetector(
            behavior: HitTestBehavior.opaque, // AppText bỏ qua chạm (IgnorePointer)
            key: const Key('pick-client'),
            onTap: _pickClient,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
              decoration: BoxDecoration(
                color: ColorName.grayF3,
                borderRadius: BorderRadius.circular(12.r),
                border: Border.all(color: ColorName.whiteEE),
              ),
              child: Row(
                children: [
                  Icon(Icons.person_outline_rounded, size: 20.w, color: ColorName.gray77),
                  SizedBox(width: 10.w),
                  Expanded(
                    child: AppText(
                      _client?.name ?? 'Chọn khách hàng',
                      textColor: _client == null ? ColorName.grayAA : ColorName.black07,
                      textAlign: TextAlign.left,
                    ),
                  ),
                  Icon(Icons.arrow_forward_ios_rounded, size: 14.w, color: Colors.grey),
                ],
              ),
            ),
          ),
          _label('Tên dự án'),
          AppTextField(
            key: const Key('project-name'),
            controller: _name,
            hintText: 'VD: Sơn phòng ngủ nhà anh Nam',
            borderRadius: BorderRadius.circular(12.r),
          ),
          _label('Địa chỉ công trình'),
          AppTextField(
            key: const Key('project-address'),
            controller: _address,
            hintText: 'Số nhà, đường, quận',
            borderRadius: BorderRadius.circular(12.r),
            maxLines: 2,
          ),
          Wrap(
            spacing: 4,
            children: [
              for (final (gps, icon, text) in const [
                (false, Icons.map_outlined, 'Chọn trên bản đồ'),
                (true, Icons.my_location, 'Lấy vị trí hiện tại'),
              ])
                TextButton.icon(
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  icon: Icon(icon, size: 16),
                  label: AppText(text, fontSize: 13, textColor: ColorName.primary),
                  onPressed: () => _pickPlace(gps),
                ),
            ],
          ),
          if (_error != null)
            AppText(
              _error,
              textColor: Colors.red,
              fontSize: 13,
              maxLines: 3,
              padding: EdgeInsets.only(top: 8.h),
            ),
          SizedBox(height: 16.h),
          AppButton(
            key: const Key('create-project'),
            title: 'Tạo dự án + gửi lời mời',
            isLoading: _saving,
            onPressed: _saving ? null : _submit,
          ),
        ],
      ),
    ),
  );
}
