import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart';

import '../../../core/maps/geo_point.dart';

/// 8 trạng thái dự án (máy trạng thái ở gateway, docs/01-requirements/state-machines.md), theo thứ tự nghiệp vụ.
/// Hiện như nhãn trạng thái của app cũ (chip lọc + chấm màu), nhưng không tự thêm/xoá được.
enum ProjectStatus {
  surveying('surveying', 'Khảo sát', Color(0xFFEC4899), 'Mới tạo dự án, đang đo khu vực và lập dự toán.'),
  quoted('quoted', 'Đã báo giá', Color(0xFFF59E0B), 'Tự chuyển khi gửi báo giá đầu tiên cho khách.'),
  contracted(
    'contracted',
    'Đã ký',
    Color(0xFF3B82F6),
    'Tự chuyển khi khách duyệt báo giá (sinh hợp đồng + đợt thanh toán).',
  ),
  inProgress('in_progress', 'Đang thi công', Color(0xFF8B5CF6), 'Tự chuyển khi cập nhật tiến độ lần đầu.'),
  acceptance('acceptance', 'Nghiệm thu', Color(0xFF06B6D4), 'Tự chuyển khi tiến độ chung đạt 100%.'),
  warranty('warranty', 'Bảo hành', Color(0xFF14B8A6), 'Tự chuyển khi khách nhận bàn giao.'),
  closed('closed', 'Đóng', Color(0xFF22C55E), 'Thợ đóng dự án khi hết việc bảo hành.'),
  cancelled('cancelled', 'Huỷ', Color(0xFF9CA3AF), 'Thợ huỷ được khi chưa ký hợp đồng.');

  const ProjectStatus(this.code, this.label, this.color, this.howTo);

  final String code;
  final String label;
  final Color color;

  /// Khi nào dự án tới trạng thái này (hiện trong sheet trạng thái).
  final String howTo;

  static ProjectStatus fromCode(String code) =>
      values.firstWhere((s) => s.code == code, orElse: () => ProjectStatus.surveying);

  /// Bước thợ tự bấm được từ trạng thái này (còn lại tự chuyển theo nghiệp vụ). Server vẫn kiểm.
  /// Trả về tên lệnh gateway: POST /v1/projects/{id}/{action}.
  String? manualActionTo(ProjectStatus to) => switch ((this, to)) {
    (ProjectStatus.surveying || ProjectStatus.quoted, ProjectStatus.cancelled) => 'cancel',
    (ProjectStatus.warranty, ProjectStatus.closed) => 'close',
    _ => null,
  };
}

class Project extends Equatable {
  const Project({
    required this.id,
    required this.name,
    required this.address,
    required this.status,
    this.clientUid,
    this.location,
    this.createdAt,
    this.counterpartName,
    this.valueVnd,
    this.valueSource,
  });

  final String id;
  final String name;
  final String address;
  final String status;
  final String? clientUid;

  /// Vị trí công trình trên bản đồ (nếu đã chọn).
  final Place? location;
  final DateTime? createdAt;

  /// Thợ xem: tên khách trong danh bạ. Khách xem: tên đơn vị / tên thợ.
  final String? counterpartName;

  /// Giá trị trên thẻ dự án: HĐ → báo giá mới nhất → dự toán mới nhất (gateway chọn, không tính ở app).
  final num? valueVnd;

  /// contract | quote | estimate
  final String? valueSource;

  ProjectStatus get projectStatus => ProjectStatus.fromCode(status);

  /// Đã gửi lời mời nhưng khách chưa chấp nhận.
  bool get awaitingClient => clientUid == null;

  factory Project.fromJson(Map<String, dynamic> j) => Project(
    id: j['id'] as String,
    name: j['name'] as String,
    address: j['address'] as String,
    status: j['status'] as String,
    clientUid: j['clientUid'] as String?,
    location: Place.tryParse(j['location']),
    createdAt: DateTime.tryParse(j['createdAt'] as String? ?? ''),
    counterpartName: j['counterpartName'] as String?,
    valueVnd: j['valueVnd'] as num?,
    valueSource: j['valueSource'] as String?,
  );

  @override
  List<Object?> get props => [
    id,
    name,
    address,
    status,
    clientUid,
    location,
    createdAt,
    counterpartName,
    valueVnd,
    valueSource,
  ];
}
