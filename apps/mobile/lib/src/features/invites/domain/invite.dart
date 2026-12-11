import 'package:equatable/equatable.dart';

class Invite extends Equatable {
  const Invite({required this.id, required this.status, required this.projectName, required this.projectAddress});

  final String id;
  final String status;
  final String projectName;
  final String projectAddress;

  factory Invite.fromJson(Map<String, dynamic> j) {
    final p = (j['project'] as Map<String, dynamic>?) ?? const {};
    return Invite(
      id: j['id'] as String,
      status: j['status'] as String,
      projectName: (p['name'] as String?) ?? '(dự án)',
      projectAddress: (p['address'] as String?) ?? '',
    );
  }

  @override
  List<Object?> get props => [id, status, projectName, projectAddress];
}
