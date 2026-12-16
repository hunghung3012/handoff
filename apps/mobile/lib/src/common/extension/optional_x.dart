/// Chép từ app cũ (optional_x.dart), bỏ phụ thuộc dartx.
extension OptionalObject on Object? {
  bool get isNull => this == null;
  bool get isNotNull => this != null;
}

extension OptionalString on String? {
  bool get isNullOrBlank => this == null || this!.trim().isEmpty;
  bool get isNotNullOrBlank => !isNullOrBlank;
}
