import 'package:equatable/equatable.dart';

import '../../../core/maps/geo_point.dart';

class Project extends Equatable {
  const Project({required this.id, required this.name, required this.address, required this.status, this.clientUid, this.location});

  final String id;
  final String name;
  final String address;
  final String status;
  final String? clientUid;

  /// Vị trí công trình trên bản đồ (nếu đã chọn).
  final Place? location;

  factory Project.fromJson(Map<String, dynamic> j) => Project(
        id: j['id'] as String,
        name: j['name'] as String,
        address: j['address'] as String,
        status: j['status'] as String,
        clientUid: j['clientUid'] as String?,
        location: Place.tryParse(j['location']),
      );

  @override
  List<Object?> get props => [id, name, address, status, clientUid, location];
}
