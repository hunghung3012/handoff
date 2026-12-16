/// C3: mẫu bề mặt (thư viện của vision, không có giá) và bản xem trước vật liệu trên ảnh phòng.
library;

/// Bề mặt API → nhãn.
const surfaceLabels = {'floor': 'Sàn', 'wall': 'Tường', 'ceiling': 'Trần'};

class TextureSample {
  const TextureSample({required this.id, required this.name, required this.surfaces, required this.imageUrl, this.tileCm});
  final String id;
  final String name;
  final List<String> surfaces;

  /// Đường dẫn trên gateway (public), vd. /v1/retexture/textures/G01/image.
  final String imageUrl;
  final List<num>? tileCm;

  factory TextureSample.fromJson(Map<String, dynamic> j) => TextureSample(
        id: j['id'] as String,
        name: j['name'] as String,
        surfaces: [for (final s in j['surfaces'] as List) s as String],
        imageUrl: j['imageUrl'] as String,
        tileCm: (j['tileCm'] as List?)?.cast<num>(),
      );
}

class PreviewImage {
  const PreviewImage({required this.photoId, required this.url, required this.thumbUrl});
  final String photoId;

  /// Ảnh gốc, URL ký hết hạn sau 1 giờ.
  final String url;
  final String thumbUrl;

  static PreviewImage? fromJson(Object? j) => j is Map<String, dynamic>
      ? PreviewImage(photoId: j['photoId'] as String, url: j['url'] as String, thumbUrl: j['thumbUrl'] as String)
      : null;
}

class Preview {
  const Preview({
    required this.id,
    required this.status,
    required this.surfaces,
    required this.sourcePhotoId,
    this.roomId,
    this.applied = const [],
    this.notes = const [],
    this.error,
    this.before,
    this.after,
  });

  final String id;

  /// processing | done | failed
  final String status;

  /// {floor|wall|ceiling: mã mẫu}
  final Map<String, String> surfaces;
  final String sourcePhotoId;
  final String? roomId;
  final List<({String surface, String textureId, double coveragePct})> applied;
  final List<String> notes;
  final String? error;
  final PreviewImage? before;
  final PreviewImage? after;

  bool get isProcessing => status == 'processing';
  bool get isDone => status == 'done';

  /// "Sàn G03 · Tường P02"
  String get summary => [
        for (final s in const ['floor', 'wall', 'ceiling'])
          if (surfaces[s] != null) '${surfaceLabels[s]} ${surfaces[s]}',
      ].join(' · ');

  factory Preview.fromJson(Map<String, dynamic> j) => Preview(
        id: j['id'] as String,
        status: j['status'] as String,
        surfaces: (j['surfaces'] as Map).map((k, v) => MapEntry(k as String, v as String)),
        sourcePhotoId: j['sourcePhotoId'] as String,
        roomId: j['roomId'] as String?,
        applied: [
          for (final a in (j['applied'] as List? ?? const []).cast<Map<String, dynamic>>())
            (
              surface: a['surface'] as String,
              textureId: a['textureId'] as String,
              coveragePct: (a['coveragePct'] as num).toDouble(),
            ),
        ],
        notes: [for (final n in j['notes'] as List? ?? const []) n as String],
        error: j['error'] as String?,
        before: PreviewImage.fromJson(j['before']),
        after: PreviewImage.fromJson(j['after']),
      );
}
