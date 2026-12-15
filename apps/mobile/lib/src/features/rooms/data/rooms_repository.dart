import 'dart:typed_data';

import 'package:dio/dio.dart' show CancelToken;

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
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
    void Function(double fraction)? onProgress,
    CancelToken? cancelToken,
  }) =>
      _api.upload(
        '/v1/projects/$projectId/photos',
        cancelToken: cancelToken,
        fields: {'kind': kind, 'roomId': ?roomId},
        files: [for (final (b, name) in files) (b, name)],
        onProgress: onProgress,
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

  /// Chờ job đo nền (MoGe-2, CPU ~1–2 phút) xong: hỏi lại mỗi [every], tối đa [timeout].
  /// Xong → Ok(số đo chờ xác nhận); job lỗi / quá giờ → Err có thông điệp.
  Future<Result<Measurement>> waitMeasured(
    String id, {
    Duration every = const Duration(seconds: 3),
    Duration timeout = const Duration(minutes: 6),
  }) async {
    final until = DateTime.now().add(timeout);
    while (true) {
      final r = await get(id);
      switch (r) {
        case Err():
          return r;
        case Ok(:final value) when value.status == 'failed':
          return Err(ApiException('MEASURE_FAILED', value.error ?? 'AI đo không thành công'));
        case Ok(:final value) when !value.isProcessing:
          return r;
        case Ok():
          if (DateTime.now().isAfter(until)) {
            return const Err(ApiException('MEASURE_TIMEOUT', 'Quá 6 phút chưa đo xong, kéo xuống để tải lại sau'));
          }
          await Future<void>.delayed(every);
      }
    }
  }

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
