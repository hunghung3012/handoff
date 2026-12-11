import 'package:equatable/equatable.dart';

class Project extends Equatable {
  const Project({required this.id, required this.name, required this.address, required this.status, this.clientUid});

  final String id;
  final String name;
  final String address;
  final String status;
  final String? clientUid;

  factory Project.fromJson(Map<String, dynamic> j) => Project(
        id: j['id'] as String,
        name: j['name'] as String,
        address: j['address'] as String,
        status: j['status'] as String,
        clientUid: j['clientUid'] as String?,
      );

  @override
  List<Object?> get props => [id, name, address, status, clientUid];
}
