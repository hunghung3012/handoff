import 'package:equatable/equatable.dart';

import '../../../core/maps/maps.dart';

/// 1 từ khoá mặc định (data/shop-search/keywords.json ở repo, đọc qua GET /v1/shops/keywords).
class ShopKeyword extends Equatable {
  const ShopKeyword({
    required this.id,
    required this.label,
    required this.query,
    this.isDefault = false,
    this.categoryId,
  });
  final String id;
  final String label;
  final String query;

  /// Tick sẵn khi mở tab (file đánh dấu `default: true`).
  final bool isDefault;

  /// Nhóm vật liệu chọn sẵn khi "Nhập vật liệu" từ tiệm tìm ra bằng từ khoá này.
  final String? categoryId;

  factory ShopKeyword.fromJson(Map<String, dynamic> j) => ShopKeyword(
    id: j['id'] as String,
    label: j['label'] as String,
    query: j['query'] as String,
    isDefault: j['default'] as bool? ?? false,
    categoryId: j['category'] as String?,
  );

  /// Từ khoá tick sẵn: các từ đánh dấu mặc định; file không đánh dấu từ nào thì tick hết.
  static Iterable<String> defaultIds(List<ShopKeyword> all) {
    final marked = all.where((k) => k.isDefault);
    return (marked.isEmpty ? all : marked).map((k) => k.id);
  }

  @override
  List<Object?> get props => [id, label, query, isDefault, categoryId];
}

/// 1 cửa hàng quanh tâm tìm (C7). Sao / lượt đánh giá là của Google Maps. Các trường null = Google không có.
class Shop extends Equatable {
  const Shop({
    required this.id,
    required this.name,
    required this.address,
    required this.point,
    this.distanceKm,
    this.cid,
    this.rating,
    this.ratingCount = 0,
    this.phone,
    this.website,
    this.category,
    this.openingHours,
    this.thumbnailUrl,
    this.matched = const [],
  });

  final String id;
  final String? cid;
  final String name;
  final String address;
  final GeoPoint point;

  /// Đường chim bay từ tâm tìm, gateway tính (haversine). null: đại lý đã lưu (không có tâm tìm).
  final double? distanceKm;
  final double? rating;
  final int ratingCount;
  final String? phone;
  final String? website;
  final String? category;
  final Map<String, String>? openingHours;
  final String? thumbnailUrl;

  /// Nhãn các từ khoá tìm ra cửa hàng này.
  final List<String> matched;

  factory Shop.fromJson(Map<String, dynamic> j) => Shop(
    id: j['id'] as String,
    cid: j['cid'] as String?,
    name: j['name'] as String,
    address: j['address'] as String? ?? '',
    point: GeoPoint((j['lat'] as num).toDouble(), (j['lng'] as num).toDouble()),
    distanceKm: (j['distanceKm'] as num?)?.toDouble(),
    rating: (j['rating'] as num?)?.toDouble(),
    ratingCount: (j['ratingCount'] as num?)?.toInt() ?? 0,
    phone: j['phone'] as String?,
    website: j['website'] as String?,
    category: j['category'] as String?,
    openingHours: (j['openingHours'] as Map<String, dynamic>?)?.map(
      (k, v) => MapEntry(k, v as String),
    ),
    thumbnailUrl: j['thumbnailUrl'] as String?,
    matched: [for (final m in (j['matched'] as List? ?? const [])) m as String],
  );

  /// Tên thứ theo cách Google Maps tiếng Việt ghi trong giờ mở cửa (DateTime.weekday 1 = Thứ Hai).
  static const weekdayNames = [
    'Thứ Hai',
    'Thứ Ba',
    'Thứ Tư',
    'Thứ Năm',
    'Thứ Sáu',
    'Thứ Bảy',
    'Chủ Nhật',
  ];

  /// Giờ mở cửa của ngày [now], null nếu Google không có (màn hình ẩn dòng giờ).
  String? hoursOn(DateTime now) {
    final h = openingHours;
    if (h == null) return null;
    final want = weekdayNames[now.weekday - 1].toLowerCase();
    for (final e in h.entries) {
      if (e.key.trim().toLowerCase() == want) return e.value;
    }
    return null;
  }

  /// Mở trang cửa hàng trên Google Maps (có cid), không có thì chỉ đường tới toạ độ.
  Uri get mapsUri => cid != null
      ? Uri.https('www.google.com', '/maps', {'cid': cid!})
      : googleMapsDirectionsUri(point);

  /// Bản gửi lên POST /v1/me/saved-shops (bản chụp lúc lưu).
  Map<String, dynamic> toSaveJson() => {
    'placeKey': id,
    'cid': ?cid,
    'name': name,
    'address': address,
    'lat': point.lat,
    'lng': point.lng,
    'phone': ?phone,
    'website': ?website,
    'category': ?category,
    'rating': ?rating,
    'ratingCount': ratingCount,
  };

  /// Ghi chú gợi ý khi nhập vật liệu từ tiệm này: SĐT + địa chỉ.
  String get contactNote => [
    if (phone != null) 'SĐT ${phone!}',
    if (address.isNotEmpty) address,
  ].join(' · ');

  /// Có ít nhất [minReviews] lượt đánh giá mới coi số sao là đáng tin để xếp lên đầu.
  static const minReviews = 5;
  bool get trustedRating => rating != null && ratingCount >= minReviews;

  @override
  List<Object?> get props => [id, distanceKm, rating, ratingCount, matched];
}

/// Từ khoá tìm lỗi (các từ khoá khác vẫn có kết quả).
class ShopSearchFailure {
  const ShopSearchFailure({
    required this.query,
    required this.labels,
    required this.message,
  });
  final String query;
  final List<String> labels;
  final String message;
}

class ShopSearchResult {
  const ShopSearchResult({
    required this.center,
    required this.items,
    this.failed = const [],
    this.radiusKm,
    this.truncated = 0,
  });
  final GeoPoint center;

  /// Gateway chỉ giữ tiệm trong bán kính này (km).
  final double? radiusKm;

  /// Số tiệm trong bán kính bị cắt vì vượt giới hạn số kết quả.
  final int truncated;

  /// Gateway đã sắp gần → xa.
  final List<Shop> items;
  final List<ShopSearchFailure> failed;

  factory ShopSearchResult.fromJson(Map<String, dynamic> j) {
    final c = j['center'] as Map<String, dynamic>;
    return ShopSearchResult(
      center: GeoPoint(
        (c['lat'] as num).toDouble(),
        (c['lng'] as num).toDouble(),
      ),
      items: [
        for (final x in j['items'] as List)
          Shop.fromJson(x as Map<String, dynamic>),
      ],
      radiusKm: (j['radiusKm'] as num?)?.toDouble(),
      truncated: (j['truncated'] as num?)?.toInt() ?? 0,
      failed: [
        for (final f in (j['failed'] as List? ?? const []))
          ShopSearchFailure(
            query: (f as Map<String, dynamic>)['query'] as String,
            labels: [for (final l in f['labels'] as List) l as String],
            message: f['message'] as String,
          ),
      ],
    );
  }
}

enum ShopSort { nearest, topRated }

/// Sắp danh sách. Gần nhất: theo km. Đánh giá cao: tiệm có ≥ [Shop.minReviews] lượt lên trước (tránh tiệm 1 lượt 5★
/// đứng trên tiệm 300 lượt 4,8★), rồi sao giảm dần, rồi số lượt giảm dần, rồi gần hơn; chưa có sao xuống cuối.
List<Shop> sortShops(List<Shop> items, ShopSort sort) {
  final out = [...items];
  switch (sort) {
    case ShopSort.nearest:
      out.sort(
        (a, b) => (a.distanceKm ?? double.infinity).compareTo(
          b.distanceKm ?? double.infinity,
        ),
      );
    case ShopSort.topRated:
      int tier(Shop s) => s.trustedRating ? 0 : (s.rating != null ? 1 : 2);
      out.sort((a, b) {
        final t = tier(a).compareTo(tier(b));
        if (t != 0) return t;
        final r = (b.rating ?? 0).compareTo(a.rating ?? 0);
        if (r != 0) return r;
        final n = b.ratingCount.compareTo(a.ratingCount);
        return n != 0
            ? n
            : (a.distanceKm ?? double.infinity).compareTo(
                b.distanceKm ?? double.infinity,
              );
      });
  }
  return out;
}

/// Đại lý thợ đã lưu (bản chụp cửa hàng lúc lưu + ghi chú riêng). Mở lại không tốn lượt Serper.
class SavedShop extends Equatable {
  const SavedShop({required this.id, required this.shop, this.note});
  final String id;
  final Shop shop;
  final String? note;

  factory SavedShop.fromJson(Map<String, dynamic> j) => SavedShop(
    id: j['id'] as String,
    note: switch (j['note']) {
      final String n when n.trim().isNotEmpty => n,
      _ => null,
    },
    shop: Shop(
      id: j['placeKey'] as String,
      cid: j['cid'] as String?,
      name: j['name'] as String,
      address: j['address'] as String? ?? '',
      point: GeoPoint(
        (j['lat'] as num).toDouble(),
        (j['lng'] as num).toDouble(),
      ),
      rating: (j['rating'] as num?)?.toDouble(),
      ratingCount: (j['ratingCount'] as num?)?.toInt() ?? 0,
      phone: j['phone'] as String?,
      website: j['website'] as String?,
      category: j['category'] as String?,
    ),
  );

  @override
  List<Object?> get props => [id, shop, note];
}
