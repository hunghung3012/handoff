import 'dart:typed_data';

import 'package:dio/dio.dart' show CancelToken;

import '../../../core/network/api_client.dart';
import '../../../core/result/result.dart';
import '../domain/material.dart';
import '../domain/material_import.dart';

/// C1: danh mục vật liệu qua gateway (/v1/catalog/*, /v1/me/materials).
class CatalogRepository {
  CatalogRepository(this._api);
  final ApiClient _api;

  /// [region]: khu vực giá (da-nang, ha-noi, ho-chi-minh); bỏ trống → Đà Nẵng.
  Future<Result<List<MaterialCategory>>> categories({String? region}) => _api.get(
        '/v1/catalog/categories${region == null ? '' : '?region=$region'}',
        (j) => [for (final c in (j as Json)['items'] as List) MaterialCategory.fromJson(c as Json)],
      );

  Future<Result<MaterialSearchResult>> search(MaterialFilter f, {int page = 1, int pageSize = 20}) {
    final q = Uri(queryParameters: {...f.toQuery(), 'page': '$page', 'pageSize': '$pageSize'}).query;
    return _api.get('/v1/catalog/materials?$q', (j) {
      final m = j as Json;
      return MaterialSearchResult(
        items: [for (final x in m['items'] as List) MaterialItem.fromJson(x as Json)],
        mine: [for (final x in m['mine'] as List) MaterialItem.fromJson(x as Json)],
        total: m['total'] as int,
        page: m['page'] as int,
        document: m['document'] as Json?,
      );
    });
  }

  /// Chi tiết (văn bản nguồn, khoảng giá nhóm) — để hiển thị, giữ dạng Json.
  Future<Result<Json>> detail(String id) => _api.get('/v1/catalog/materials/${Uri.encodeComponent(id)}', (j) => j as Json);

  /// C6 [4]: chi tiết vật liệu của thợ.
  Future<Result<MaterialDetail>> materialDetail(String id) =>
      _api.get('/v1/me/materials/${Uri.encodeComponent(id)}', (j) => MaterialDetail.fromJson(j as Json));

  Future<Result<List<MaterialItem>>> mine() => _api.get(
        '/v1/me/materials',
        (j) => [for (final x in (j as Json)['items'] as List) MaterialItem.fromJson(x as Json)],
      );

  Future<Result<MaterialItem>> saveMine({
    String? id,
    required String categoryId,
    required String name,
    String? brand,
    String? spec,
    required int unitPriceVnd,
    String? note,
    String? code,
    String? color,
    String? origin,
    String? supplier,
    String? quotedAt,
    String? fromCatalogId,
    String? unit,
    String? via,
  }) {
    final body = {
      'categoryId': categoryId,
      'name': name,
      if (brand != null && brand.isNotEmpty) 'brand': brand,
      if (spec != null && spec.isNotEmpty) 'spec': spec,
      'unitPriceVnd': unitPriceVnd,
      if (note != null && note.isNotEmpty) 'note': note,
      if (code != null && code.isNotEmpty) 'code': code,
      if (color != null && color.isNotEmpty) 'color': color,
      if (origin != null && origin.isNotEmpty) 'origin': origin,
      if (supplier != null && supplier.isNotEmpty) 'supplier': supplier,
      if (quotedAt != null && quotedAt.isNotEmpty) 'quotedAt': quotedAt,
      'fromCatalogId': ?fromCatalogId,
      'unit': ?unit,
      'via': ?via,
    };
    parse(dynamic j) => MaterialItem.fromJson(j as Json);
    return id == null ? _api.post('/v1/me/materials', body, parse) : _api.patch('/v1/me/materials/$id', body, parse);
  }

  Future<Result<void>> deleteMine(String id) => _api.delete('/v1/me/materials/$id');

  Future<Result<MaterialItem>> uploadPhoto(
    String id,
    Uint8List bytes,
    String filename, {
    void Function(double)? onProgress,
    CancelToken? cancelToken,
  }) =>
      _api.upload(
        cancelToken: cancelToken,
        '/v1/me/materials/$id/photo',
        fields: const {},
        files: [(bytes, filename)],
        parse: (j) => MaterialItem.fromJson(j as Json),
        onProgress: onProgress,
      );

  // ----------------------------------------------------------------- số 13: nhập vật liệu từ file
  /// File Excel mẫu (tiêu đề cột cố định + sheet nhóm vật liệu).
  Future<Result<Uint8List>> importTemplate() => _api.getBytes('/v1/me/materials/import-template.xlsx');

  /// mode: template | ai. Qua AI: server chạy luôn lượt đầu (AI đọc file, hỏi lại) → có thể vài chục giây.
  Future<Result<ImportSession>> startImport(String mode, Uint8List bytes, String filename, {void Function(double)? onProgress}) =>
      _api.upload(
        '/v1/me/materials/imports',
        fields: {'mode': mode},
        files: [(bytes, filename)],
        parse: (j) => ImportSession.fromJson(j as Json),
        onProgress: onProgress,
      );

  Future<Result<ImportSession>> importSession(String id) =>
      _api.get('/v1/me/materials/imports/$id', (j) => ImportSession.fromJson(j as Json));

  /// C6 [7]: phiên nhập qua AI của thợ (`open` đang dở, `done` đã nhập), mới nhất trước.
  Future<Result<List<ImportSessionSummary>>> aiImports({String? status}) => _api.get(
    '/v1/me/materials/imports${status == null ? '' : '?status=$status'}',
    (j) => [for (final x in j['items'] as List) ImportSessionSummary.fromJson(x as Json)],
  );

  /// C6 [7]: xoá phiên nhập dở (file gốc xoá theo).
  Future<Result<void>> deleteAiImport(String id) => _api.delete('/v1/me/materials/imports/$id');

  /// C6 [5]: mở chat ngay cả khi chưa có tài liệu.
  Future<Result<ImportSession>> createAiImport() => _api.post(
    '/v1/me/materials/imports', const {'mode': 'ai'}, (j) => ImportSession.empty(j['id'] as String),
  );

  static List<ImportFile> _files(dynamic j) =>
      [for (final item in j['items'] as List) ImportFile.fromJson(item as Json)];

  /// C6 [5]: một đợt tải tạo một lượt AI nền, tiến độ từ Dio tính trên cả multipart.
  Future<Result<List<ImportFile>>> uploadImportFiles(String id, List<(Uint8List, String)> files,
      {void Function(double)? onProgress}) => _api.upload(
    '/v1/me/materials/imports/$id/files', fields: const {}, files: files, parse: _files, onProgress: onProgress,
  );

  /// C6 [5]: trạng thái file khi mở lưới hoặc mất socket.
  Future<Result<List<ImportFile>>> importFiles(String id) => _api.get('/v1/me/materials/imports/$id/files', _files);

  /// C6 [5]: URL ký mới và dữ liệu riêng từng file.
  Future<Result<ImportFile>> importFile(String id, String fileId) =>
      _api.get('/v1/me/materials/imports/$id/files/$fileId', (j) => ImportFile.fromJson(j as Json));

  /// C6 [5]: gateway dựng lại bảng sau khi xoá.
  Future<Result<void>> deleteImportFile(String id, String fileId) =>
      _api.delete('/v1/me/materials/imports/$id/files/$fileId');

  /// C6 [4]: lấy các bảng thô của file gốc để xem đối chiếu.
  Future<Result<ImportSource>> importSource(String id) =>
      _api.get('/v1/me/materials/imports/$id/source', (j) => ImportSource.fromJson(j as Json));

  Future<Result<ImportSession>> sendImportMessage(String id, String text) =>
      _api.post('/v1/me/materials/imports/$id/messages', {'text': text}, (j) => ImportSession.fromJson(j as Json));

  Future<Result<ImportResult>> commitImport(String id, {List<String> skipRefs = const []}) => _api.post(
        '/v1/me/materials/imports/$id/commit',
        {'skipRefs': skipRefs},
        (j) => ImportResult(((j as Json)['created'] as num).toInt(), (j['updated'] as num).toInt(), (j['skipped'] as num? ?? 0).toInt()),
      );
}
