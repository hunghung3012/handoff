import 'dart:convert';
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

  Future<Result<void>> add(String projectId, String name) =>
      _api.post('/v1/projects/$projectId/rooms', {'name': name}, (_) {});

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

  /// B2+B3: 2 ảnh vuông góc + thang đo → gateway → vision (MoGe-2). Trả ngay trạng thái processing.
  Future<Result<Measurement>> addPhotos(
    String projectId,
    String roomId, {
    required List<(Uint8List, String)> photos,
    double? markerMm,
    double? knownLengthM,
    String knownSide = 'dai',
  }) =>
      _api.post(
        '/v1/projects/$projectId/rooms/$roomId/measurements/photo',
        {
          'photos': [for (final (bytes, mime) in photos) 'data:$mime;base64,${base64Encode(bytes)}'],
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
