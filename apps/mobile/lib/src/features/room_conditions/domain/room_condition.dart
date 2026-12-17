import 'package:flutter/material.dart';

/// B6: tình trạng khu vực từ ảnh tường (docs/01-requirements/features/b6-room-condition.md).
/// Gateway lọc lỗi ≥ 60 %, gộp theo khu vực, giữ tick; app chỉ hiển thị.

/// Màu cố định theo loại lỗi: dùng chung cho chấm, khung trên ảnh, nhãn.
const defectColors = <String, Color>{
  'Algae': Color(0xFF16A34A),
  'Dampness': Color(0xFF2563EB),
  'Major_Crack': Color(0xFFDC2626),
  'Minor_Crack': Color(0xFFF97316),
  'Peeling': Color(0xFFA855F7),
  'Spalling': Color(0xFF92400E),
  'Stain': Color(0xFFCA8A04),
  'Normal': Color(0xFF64748B),
};

const defectIcons = <String, IconData>{
  'Algae': Icons.grass_rounded,
  'Dampness': Icons.water_drop_outlined,
  'Major_Crack': Icons.bolt_rounded,
  'Minor_Crack': Icons.timeline_rounded,
  'Peeling': Icons.layers_clear_outlined,
  'Spalling': Icons.broken_image_outlined,
  'Stain': Icons.blur_on_rounded,
};

Color defectColor(String label) => defectColors[label] ?? const Color(0xFF64748B);

String pct(double p) => '${(p * 100).round()}%';

double _d(Object? v) => (v as num?)?.toDouble() ?? 0;

class ConditionProgress {
  const ConditionProgress({this.total = 0, this.done = 0, this.failed = 0, this.percent = 0, this.running = false});
  final int total;
  final int done;
  final int failed;
  final int percent;
  final bool running;

  factory ConditionProgress.fromJson(Map<String, dynamic> j) => ConditionProgress(
    total: j['batchTotal'] as int? ?? 0,
    done: j['batchDone'] as int? ?? 0,
    failed: j['batchFailed'] as int? ?? 0,
    percent: j['percent'] as int? ?? 0,
    running: j['running'] as bool? ?? false,
  );
}

/// 1 loại lỗi đã gộp của khu vực.
class ConditionFinding {
  const ConditionFinding({
    required this.label,
    required this.labelVi,
    required this.checked,
    required this.photoCount,
    required this.regionCount,
    required this.maxConfidence,
    this.photoIds = const [],
  });
  final String label;
  final String labelVi;
  final bool checked;
  final int photoCount;
  final int regionCount;
  final double maxConfidence;

  /// Id ảnh tình trạng (không phải id ảnh dự án) có lỗi này.
  final List<String> photoIds;

  Color get color => defectColor(label);

  factory ConditionFinding.fromJson(Map<String, dynamic> j) => ConditionFinding(
    label: j['label'] as String,
    labelVi: j['labelVi'] as String,
    checked: j['checked'] as bool? ?? true,
    photoCount: j['photoCount'] as int? ?? 0,
    regionCount: j['regionCount'] as int? ?? 0,
    maxConfidence: _d(j['maxConfidence']),
    photoIds: [for (final x in (j['photoIds'] as List?) ?? const []) x as String],
  );
}

/// 1 ô lưới model đánh giá trên ảnh.
class ConditionTile {
  const ConditionTile({
    required this.box,
    required this.label,
    required this.labelVi,
    required this.confidence,
    this.uncertain = false,
  });

  /// [x0, y0, x1, y1] tỉ lệ 0..1.
  final List<double> box;
  final String label;
  final String labelVi;
  final double confidence;
  final bool uncertain;

  factory ConditionTile.fromJson(Map<String, dynamic> j) => ConditionTile(
    box: [for (final v in j['box'] as List) (v as num).toDouble()],
    label: j['label'] as String,
    labelVi: j['labelVi'] as String,
    confidence: _d(j['confidence']),
    uncertain: j['uncertain'] as bool? ?? false,
  );
}

/// Lỗi model thấy trong 1 ảnh (đã qua ngưỡng 60 %).
class PhotoFinding {
  const PhotoFinding({
    required this.label,
    required this.labelVi,
    required this.maxConfidence,
    this.wholeImage = false,
    this.tiles = const [],
  });
  final String label;
  final String labelVi;
  final double maxConfidence;
  final bool wholeImage;
  final List<(int, int)> tiles;

  factory PhotoFinding.fromJson(Map<String, dynamic> j) => PhotoFinding(
    label: j['label'] as String,
    labelVi: j['labelVi'] as String,
    maxConfidence: _d(j['maxConfidence']),
    wholeImage: j['wholeImage'] as bool? ?? false,
    tiles: [for (final t in (j['tiles'] as List?) ?? const []) ((t as List)[0] as int, t[1] as int)],
  );
}

class ConditionPhoto {
  const ConditionPhoto({
    required this.id,
    required this.status,
    this.thumbUrl,
    this.url,
    this.width,
    this.height,
    this.tiles = const [],
    this.findings = const [],
    this.error,
  });
  final String id;

  /// processing | done | failed
  final String status;
  final String? thumbUrl;
  final String? url;
  final int? width;
  final int? height;
  final List<ConditionTile> tiles;
  final List<PhotoFinding> findings;
  final String? error;

  bool get processing => status == 'processing';
  bool get failed => status == 'failed';
  bool get hasDefect => findings.isNotEmpty;

  factory ConditionPhoto.fromJson(Map<String, dynamic> j) => ConditionPhoto(
    id: j['id'] as String,
    status: j['status'] as String,
    thumbUrl: j['thumbUrl'] as String?,
    url: j['url'] as String?,
    width: j['width'] as int?,
    height: j['height'] as int?,
    tiles: [for (final t in (j['tiles'] as List?) ?? const []) ConditionTile.fromJson(t as Map<String, dynamic>)],
    findings: [for (final f in (j['findings'] as List?) ?? const []) PhotoFinding.fromJson(f as Map<String, dynamic>)],
    error: j['error'] as String?,
  );
}

/// Ảnh nhỏ cho thẻ ngoài.
class ConditionThumb {
  const ConditionThumb({required this.id, required this.thumbUrl, required this.status, this.hasDefect = false});
  final String id;
  final String thumbUrl;
  final String status;
  final bool hasDefect;

  factory ConditionThumb.fromJson(Map<String, dynamic> j) => ConditionThumb(
    id: j['id'] as String,
    thumbUrl: j['thumbUrl'] as String,
    status: j['status'] as String,
    hasDefect: j['hasDefect'] as bool? ?? false,
  );
}

/// Tình trạng 1 khu vực. [photos] chỉ có khi đọc chi tiết.
class RoomCondition {
  const RoomCondition({
    required this.roomId,
    required this.roomName,
    this.photoCount = 0,
    this.progress = const ConditionProgress(),
    this.findings = const [],
    this.confirmedAt,
    this.needsConfirm = false,
    this.thumbs = const [],
    this.photos = const [],
  });
  final String roomId;
  final String roomName;
  final int photoCount;
  final ConditionProgress progress;
  final List<ConditionFinding> findings;
  final String? confirmedAt;
  final bool needsConfirm;
  final List<ConditionThumb> thumbs;
  final List<ConditionPhoto> photos;

  bool get empty => photoCount == 0;
  bool get confirmed => confirmedAt != null;
  List<ConditionFinding> get checked => [
    for (final f in findings)
      if (f.checked) f,
  ];

  /// Ảnh có lỗi [label], theo thứ tự thêm (ảnh mới xong tự thêm vào cuối).
  List<ConditionPhoto> photosWith(String label) => [
    for (final p in photos)
      if (p.findings.any((f) => f.label == label)) p,
  ];

  factory RoomCondition.fromJson(Map<String, dynamic> j) => RoomCondition(
    roomId: j['roomId'] as String,
    roomName: j['roomName'] as String? ?? '',
    photoCount: j['photoCount'] as int? ?? 0,
    progress: ConditionProgress.fromJson((j['progress'] as Map<String, dynamic>?) ?? const {}),
    findings: [
      for (final f in (j['findings'] as List?) ?? const []) ConditionFinding.fromJson(f as Map<String, dynamic>),
    ],
    confirmedAt: j['confirmedAt'] as String?,
    needsConfirm: j['needsConfirm'] as bool? ?? false,
    thumbs: [for (final t in (j['thumbs'] as List?) ?? const []) ConditionThumb.fromJson(t as Map<String, dynamic>)],
    photos: [for (final p in (j['photos'] as List?) ?? const []) ConditionPhoto.fromJson(p as Map<String, dynamic>)],
  );
}
