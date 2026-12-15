import 'dart:typed_data';

import 'package:dio/dio.dart' show CancelToken;

import '../../../core/network/api_client.dart';
import '../../../core/result/result.dart';
import '../domain/material.dart';

/// C1: danh mục vật liệu qua gateway (/v1/catalog/*, /v1/me/materials).
class CatalogRepository {
  CatalogRepository(this._api);
  final ApiClient _api;

  Future<Result<List<MaterialCategory>>> categories() => _api.get(
        '/v1/catalog/categories',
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
      );
    });
  }

  /// Chi tiết (văn bản nguồn, khoảng giá nhóm) — để hiển thị, giữ dạng Json.
  Future<Result<Json>> detail(String id) => _api.get('/v1/catalog/materials/${Uri.encodeComponent(id)}', (j) => j as Json);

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
  }) {
    final body = {
      'categoryId': categoryId,
      'name': name,
      if (brand != null && brand.isNotEmpty) 'brand': brand,
      if (spec != null && spec.isNotEmpty) 'spec': spec,
      'unitPriceVnd': unitPriceVnd,
      if (note != null && note.isNotEmpty) 'note': note,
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
}
