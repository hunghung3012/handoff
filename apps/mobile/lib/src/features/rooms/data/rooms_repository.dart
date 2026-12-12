import 'dart:typed_data';

import '../../../core/network/api_client.dart';
import '../../../core/result/result.dart';
import '../domain/room.dart';

class RoomsRepository {
  RoomsRepository(this._api);
  final ApiClient _api;

  Future<Result<List<Room>>> list(String projectId) => _api.get(
        '/v1/projects/$projectId/rooms',
        (j) => [for (final r in j['items'] as List) Room.fromJson(r as Map<String, dynamic>)],
      );

  Future<Result<void>> add(String projectId, String name, String kind) =>
      _api.post('/v1/projects/$projectId/rooms', {'name': name, 'kind': kind}, (_) {});

  Future<Result<void>> update(String projectId, String roomId, {String? name, String? kind}) =>
      _api.patch('/v1/projects/$projectId/rooms/$roomId', {'name': ?name, 'kind': ?kind}, (_) {});

  /// B4: nhập tay → chờ xác nhận.
  Future<Result<Measurement>> addManual(
    String projectId,
    String roomId, {
    required String lengthM,
    required String widthM,
    required String heightM,
  }) =>
      _api.post(
        '/v1/projects/$projectId/rooms/$roomId/measurements',
        {'lengthM': lengthM, 'widthM': widthM, 'heightM': heightM},
        (j) => Measurement.fromJson(j as Map<String, dynamic>),
      );

  /// B2: tải ảnh lên gateway (lưu Cloudinary, ADR-0007). Trả id + URL thu nhỏ.
  Future<Result<List<PhotoRef>>> uploadPhotos(
    String projectId, {
    required String kind,
    String? roomId,
    required List<(Uint8List, String)> files,
  }) =>
      _api.upload(
        '/v1/projects/$projectId/photos',
        fields: {'kind': kind, 'roomId': ?roomId},
        files: [for (final (b, name) in files) (b, name)],
        parse: (j) => [for (final p in j['items'] as List) PhotoRef.fromJson(p as Map<String, dynamic>)],
      );

  Future<Result<List<PhotoRef>>> photos(String projectId, {String? roomId, String? kind}) => _api.get(
        '/v1/projects/$projectId/photos?${[if (roomId != null) 'roomId=$roomId', if (kind != null) 'kind=$kind'].join('&')}',
        (j) => [for (final p in j['items'] as List) PhotoRef.fromJson(p as Map<String, dynamic>)],
      );

  /// B3: đo từ 2 ảnh đã tải (MoGe-2, job nền). Trả ngay trạng thái processing.
  Future<Result<Measurement>> measureFromPhotos(
    String projectId,
    String roomId, {
    required List<String> photoIds,
    double? markerMm,
    double? knownLengthM,
    String knownSide = 'dai',
  }) =>
      _api.post(
        '/v1/projects/$projectId/rooms/$roomId/measurements/photo',
        {
          'photoIds': photoIds,
          'scale': {
            'markerMm': ?markerMm,
            'knownLengthM': ?knownLengthM,
            'knownSide': knownSide,
          },
        },
        (j) => Measurement.fromJson(j as Map<String, dynamic>),
      );

  Future<Result<Measurement>> get(String id) =>
      _api.get('/v1/measurements/$id', (j) => Measurement.fromJson(j as Map<String, dynamic>));

  /// B4/B5: xác nhận, có thể sửa số + nhập cửa đi/cửa sổ.
  Future<Result<Measurement>> confirm(
    String id, {
    String? lengthM,
    String? widthM,
    String? heightM,
    List<Opening>? openings,
  }) =>
      _api.post(
        '/v1/measurements/$id/confirm',
        {
          'lengthM': ?lengthM,
          'widthM': ?widthM,
          'heightM': ?heightM,
          if (openings != null) 'openings': [for (final o in openings) o.toJson()],
        },
        (j) => Measurement.fromJson(j as Map<String, dynamic>),
      );
}
