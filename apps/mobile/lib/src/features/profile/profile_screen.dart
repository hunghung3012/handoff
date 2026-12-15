import 'dart:async';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../common/common.dart';
import '../../core/di/injector.dart';
import '../catalog/presentation/my_materials_screen.dart';
import '../../core/maps/maps.dart';
import '../../core/network/api_client.dart';
import '../../core/result/result.dart';

typedef Json = Map<String, dynamic>;

class ProfileRepository {
  ProfileRepository(this._api);
  final ApiClient _api;

  Future<Result<Json>> get() => _api.get('/v1/me/profile', (j) => j as Json);

  Future<Result<Json>> save(Json body) => _api.put('/v1/me/profile', body, (j) => j as Json);

  Future<Result<Json>> uploadLogo(List<int> bytes, String filename, {void Function(double)? onProgress, CancelToken? cancelToken}) =>
      _api.upload(
        '/v1/me/profile/logo',
        cancelToken: cancelToken,
        fields: const {},
        files: [(bytes, filename)],
        onProgress: onProgress,
        parse: (j) => j as Json,
      );
}

/// A2: hồ sơ thợ — in lên báo giá, hợp đồng, biên bản; khách xem trên dự án.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _repo = getIt<ProfileRepository>();
  final _f = {
    for (final k in const ['displayName', 'phone', 'email', 'companyName', 'address', 'taxCode']) k: TextEditingController(),
  };
  String? _logoUrl;
  Place? _office;
  bool _exists = false;
  bool _busy = false;

  /// Chưa tải xong lần đầu → khung chờ (không hiện form trống như thể chưa có hồ sơ).
  bool _loaded = false;
  String? _loadError;

  static const _labels = {
    'displayName': 'Tên hiển thị (bắt buộc)',
    'phone': 'Số điện thoại',
    'email': 'Email',
    'companyName': 'Tên đơn vị / đội thợ',
    'address': 'Địa chỉ',
    'taxCode': 'Mã số thuế (nếu có)',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    final r = await getIt<BackgroundTasks>().run('Tải hồ sơ', (_) => _repo.get(), silent: true);
    if (!mounted) return;
    setState(() {
      switch (r) {
        case Ok(:final value):
          _fill(value);
          _loaded = true;
        // 404 = chưa có hồ sơ: form trống là đúng. Lỗi khác (mạng…) → báo + Thử lại.
        case Err(:final error) when error.status == 404:
          _exists = false;
          _loaded = true;
        case Err(:final error):
          _loadError = error.message;
      }
    });
  }

  void _fill(Json p) {
    _exists = true;
    _f['displayName']!.text = p['displayName'] as String? ?? '';
    _f['phone']!.text = p['phoneE164'] as String? ?? '';
    _f['email']!.text = p['emailLower'] as String? ?? '';
    for (final k in const ['companyName', 'address', 'taxCode']) {
      _f[k]!.text = p[k] as String? ?? '';
    }
    _logoUrl = p['logoUrl'] as String?;
    _office = Place.tryParse(p['officeLocation']);
  }

  void _toast(String m) => context.toast(m);

  Future<void> _save() async {
    setState(() => _busy = true);
    final body = {
      for (final e in _f.entries)
        if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
      'officeLocation': ?_office?.toJson(),
    };
    final r = await _repo.save(body);
    if (!mounted) return;
    setState(() => _busy = false);
    r.when(ok: (p) => setState(() => _fill(p)), err: (e) => _toast(e.message));
    if (r is Ok) _toast('Đã lưu hồ sơ');
  }

  /// Chọn vị trí văn phòng bằng cùng bộ chọn bản đồ với dự án; ô Địa chỉ trống thì điền luôn.
  Future<void> _pickOffice() async {
    final p = await pickLocation(context, initial: _office, title: 'Vị trí văn phòng');
    if (p == null || !mounted) return;
    setState(() {
      _office = p;
      if (_f['address']!.text.trim().isEmpty) _f['address']!.text = p.addressText;
    });
  }

  Future<void> _logo() async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1200);
    if (f == null) return;
    final upload = UploadController<Json>(
      tasks: getIt<BackgroundTasks>(),
      upload: (file, onProgress, cancel) => _repo.uploadLogo(file.bytes, file.name, onProgress: onProgress, cancelToken: cancel),
    );
    // Hồ sơ cập nhật khi logo xong (kể cả sau khi bấm Thử lại trên ô ảnh).
    upload.addListener(() {
      if (mounted && !upload.busy && upload.results.isNotEmpty) setState(() => _fill(upload.results.last));
    });
    if (mounted) unawaited(showUploadSheet(context, upload, title: 'Logo', retryLabel: 'Tải lại logo'));
    // Báo xong / lỗi + Thử lại do TaskFeedback lo.
    await upload.start([UploadFile(f.name, await f.readAsBytes())], label: 'Tải logo', success: (_) => 'Đã tải logo lên');
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return _loadError != null
          ? ErrorState(message: _loadError!, onRetry: _load)
          : const SkeletonList.cards(count: 1, lines: 7);
    }
    return _form(context);
  }

  Widget _form(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
        Text('Thông tin này in lên báo giá, hợp đồng và biên bản.', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 8),
        for (final e in _f.entries)
          TextField(controller: e.value, decoration: InputDecoration(labelText: _labels[e.key])),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _pickOffice,
            icon: const Icon(Icons.map_outlined, size: 18),
            label: Text(_office == null ? 'Chọn vị trí văn phòng trên bản đồ' : 'Đổi vị trí văn phòng'),
          ),
        ),
        if (_office != null) PlacePreview(place: _office!, height: 120),
        const SizedBox(height: 12),
        FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Đang lưu…' : 'Lưu hồ sơ')),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MyMaterialsScreen())),
          icon: const Icon(Icons.inventory_2_outlined),
          label: const Text('Vật liệu của tôi (giá thợ nhập) · xem công bố giá'),
        ),
        const Divider(height: 32),
        Row(children: [
          if (_logoUrl != null)
            ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.network(_logoUrl!, width: 64, height: 64))
          else
            const Icon(Icons.image_outlined, size: 64),
          const SizedBox(width: 12),
          OutlinedButton(
            onPressed: _exists ? _logo : null,
            child: Text(_exists ? 'Chọn logo (PNG/JPG)' : 'Lưu hồ sơ trước khi thêm logo'),
          ),
        ]),
      ]);
}
