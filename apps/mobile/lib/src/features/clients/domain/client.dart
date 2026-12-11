import 'package:equatable/equatable.dart';

/// Khách hàng của thợ (A3).
class Client extends Equatable {
  const Client({required this.id, required this.name, this.phone, this.email, this.linkedUid});

  final String id;
  final String name;
  final String? phone;
  final String? email;
  final String? linkedUid;

  bool get hasAccount => linkedUid != null;

  factory Client.fromJson(Map<String, dynamic> j) => Client(
        id: j['id'] as String,
        name: j['name'] as String,
        phone: j['phoneE164'] as String?,
        email: j['emailLower'] as String?,
        linkedUid: j['linkedUid'] as String?,
      );

  @override
  List<Object?> get props => [id, name, phone, email, linkedUid];
}
