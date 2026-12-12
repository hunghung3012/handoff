/// Nhãn hiển thị dùng chung. Đổi từ ngữ ở MỘT chỗ này (vd. "Khu vực" → "Công trình").
/// Model/API vẫn là `room` (docs/00-overview/glossary.md).
abstract final class L {
  /// Đơn vị con của dự án: phòng, ban công, hành lang, cầu thang...
  static const area = 'Khu vực';
  static const areaLower = 'khu vực';
  static const addArea = 'Thêm $areaLower';
  static const areaName = 'Tên $areaLower';
  static const areaKind = 'Loại $areaLower';
  static const noAreas = 'Chưa có $areaLower nào.';

  /// Loại khu vực: key khớp `ROOM_KINDS` ở gateway.
  static const areaKinds = {
    'bedroom': 'Phòng ngủ',
    'living': 'Phòng khách',
    'kitchen': 'Bếp',
    'wc': 'WC / phòng tắm',
    'balcony': 'Ban công',
    'corridor': 'Hành lang',
    'stairs': 'Cầu thang',
    'other': 'Khác',
  };
}
