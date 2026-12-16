import 'package:equatable/equatable.dart';

/// Khách hàng trong danh bạ của thợ (A3, như module client của app cũ).
/// [name], [address], [note] do thợ đặt; [selfName], [selfAddress] là khách tự khai trong hồ sơ của mình.
class Client extends Equatable {
  const Client({
    required this.id,
    required this.name,
    this.phone,
    this.email,
    this.linkedUid,
    this.address,
    this.note,
    this.selfName,
    this.selfAddress,
  });

  final String id;
  final String name;
  final String? phone;
  final String? email;
  final String? linkedUid;
  final String? address;
  final String? note;
  final String? selfName;
  final String? selfAddress;

  bool get hasAccount => linkedUid != null;

  /// Khách tự đặt tên khác tên thợ lưu → hiện kèm.
  String? get differentSelfName => selfName != null && selfName!.trim() != name.trim() ? selfName : null;

  factory Client.fromJson(Map<String, dynamic> j) => Client(
    id: j['id'] as String,
    name: j['name'] as String,
    phone: j['phoneE164'] as String?,
    email: j['emailLower'] as String?,
    linkedUid: j['linkedUid'] as String?,
    address: j['address'] as String?,
    note: j['note'] as String?,
    selfName: j['selfName'] as String?,
    selfAddress: j['selfAddress'] as String?,
  );

  @override
  List<Object?> get props => [id, name, phone, email, linkedUid, address, note, selfName, selfAddress];
}
