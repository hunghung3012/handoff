/// Phòng + số đo (B1–B5). Kích thước là chuỗi decimal từ gateway, app chỉ hiển thị, không tính.
class Opening {
  const Opening({required this.name, required this.widthM, required this.heightM, this.count = 1});
  final String name;
  final String widthM;
  final String heightM;
  final int count;

  factory Opening.fromJson(Map<String, dynamic> j) => Opening(
        name: j['name'] as String,
        widthM: j['widthM'] as String,
        heightM: j['heightM'] as String,
        count: (j['count'] as num).toInt(),
      );

  Map<String, dynamic> toJson() => {'name': name, 'widthM': widthM, 'heightM': heightM, 'count': count};
}

class Measurement {
  const Measurement({
    required this.id,
    required this.status,
    required this.source,
    this.lengthM,
    this.widthM,
    this.heightM,
    this.ai,
    this.notes = const [],
    this.openings = const [],
    this.areas,
    this.error,
    this.photoIds = const [],
  });

  final String id;

  /// processing | awaiting_confirmation | confirmed | failed
  final String status;
  final String source;
  final String? lengthM;
  final String? widthM;
  final String? heightM;
  final Map<String, dynamic>? ai;
  final List<String> notes;
  final List<Opening> openings;
  final Map<String, dynamic>? areas;
  final String? error;
  final List<String> photoIds;

  bool get isProcessing => status == 'processing';
  bool get awaitingConfirmation => status == 'awaiting_confirmation';
  bool get isConfirmed => status == 'confirmed';

  String get dims => '${lengthM ?? '?'} × ${widthM ?? '?'} × ${heightM ?? '?'} m';

  factory Measurement.fromJson(Map<String, dynamic> j) => Measurement(
        id: j['id'] as String,
        status: j['status'] as String,
        source: j['source'] as String,
        lengthM: j['lengthM'] as String?,
        widthM: j['widthM'] as String?,
        heightM: j['heightM'] as String?,
        ai: j['aiResult'] as Map<String, dynamic>?,
        notes: [for (final n in (j['notes'] as List? ?? const [])) n as String],
        openings: [for (final o in (j['openings'] as List? ?? const [])) Opening.fromJson(o as Map<String, dynamic>)],
        areas: j['areas'] as Map<String, dynamic>?,
        error: j['error'] as String?,
        photoIds: [for (final p in (j['photoIds'] as List? ?? const [])) p as String],
      );
}

class Room {
  const Room({required this.id, required this.name, this.kind = 'other', this.measurement, this.latest});
  final String id;
  final String name;

  /// Loại khu vực (L.areaKinds).
  final String kind;

  /// Số đo đã xác nhận đang dùng.
  final Measurement? measurement;

  /// Số đo mới nhất (có thể đang đo / chờ xác nhận).
  final Measurement? latest;

  factory Room.fromJson(Map<String, dynamic> j) => Room(
        id: j['id'] as String,
        name: j['name'] as String,
        kind: j['kind'] as String? ?? 'other',
        measurement: j['measurement'] == null ? null : Measurement.fromJson(j['measurement'] as Map<String, dynamic>),
        latest: j['latest'] == null ? null : Measurement.fromJson(j['latest'] as Map<String, dynamic>),
      );
}

/// Ảnh đã lưu (Cloudinary). App chỉ giữ id + URL thu nhỏ ký sẵn.
class PhotoRef {
  const PhotoRef({required this.id, required this.kind, required this.thumbUrl, this.roomId});
  final String id;
  final String kind;
  final String thumbUrl;
  final String? roomId;

  factory PhotoRef.fromJson(Map<String, dynamic> j) => PhotoRef(
        id: j['id'] as String,
        kind: j['kind'] as String,
        thumbUrl: j['thumbUrl'] as String,
        roomId: j['roomId'] as String?,
      );
}
