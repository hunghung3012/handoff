typedef Json = Map<String, dynamic>;

/// C8: 1 món tìm thấy trên mạng. Giá chỉ để tham khảo; đơn vị và giá m² do estimator đọc từ tên món.
class MarketItem {
  const MarketItem({
    required this.id,
    required this.title,
    required this.priceVnd,
    required this.seller,
    this.imageUrl,
    this.marketplace,
    this.category = 'khac',
    this.soldBy,
    this.unitClear = false,
    this.spec,
    this.pricePerM2,
    this.unitPrices = const {},
  });

  final String id;
  final String title;

  /// Giá shop ghi.
  final int priceVnd;
  final String seller;
  final String? imageUrl;

  /// Mã sàn TMĐT (shopee, lazada, tiki…); null = tiệm.
  final String? marketplace;

  /// Nhóm vật liệu gợi ý khi lưu.
  final String category;

  /// Bán theo: tấm, viên, m2, bao, thùng…; null = chưa rõ.
  final String? soldBy;
  final bool unitClear;
  final String? spec;
  final int? pricePerM2;

  /// Giá theo từng đơn vị đọc được, vd. {tấm: 320000, m2: 107500}.
  final Map<String, int> unitPrices;

  bool get isMarketplace => marketplace != null;

  /// Tên đã ghi giá theo m² thì đó là giá thật, không phải ước tính.
  bool get perM2IsExact => soldBy == 'm2';

  factory MarketItem.fromJson(Json j) => MarketItem(
    id: j['id'] as String,
    title: j['title'] as String,
    priceVnd: (j['priceVnd'] as num).toInt(),
    seller: j['seller'] as String? ?? '',
    imageUrl: j['imageUrl'] as String?,
    marketplace: j['marketplace'] as String?,
    category: j['category'] as String? ?? 'khac',
    soldBy: j['soldBy'] as String?,
    unitClear: j['unitClear'] as bool? ?? false,
    spec: j['spec'] as String?,
    pricePerM2: (j['pricePerM2'] as num?)?.toInt(),
    unitPrices: {for (final e in (j['unitPrices'] as Map? ?? const {}).entries) e.key as String: (e.value as num).toInt()},
  );
}

/// Khoảng giá của nhóm cùng đơn vị, cùng quy cách có nhiều nơi bán nhất. Tính trên cả lần tìm, không đổi theo bộ lọc.
class MarketRange {
  const MarketRange({required this.min, required this.max, required this.soldBy, required this.spec, required this.sellers});
  final int min;
  final int max;
  final String soldBy;
  final String spec;
  final int sellers;

  factory MarketRange.fromJson(Json j) => MarketRange(
    min: (j['min'] as num).toInt(),
    max: (j['max'] as num).toInt(),
    soldBy: j['soldBy'] as String,
    spec: j['spec'] as String,
    sellers: (j['sellers'] as num).toInt(),
  );
}

class MarketResult {
  const MarketResult({required this.query, required this.searchedAt, required this.items, this.range});
  final String query;
  final DateTime searchedAt;
  final List<MarketItem> items;
  final MarketRange? range;

  factory MarketResult.fromJson(Json j) => MarketResult(
    query: j['query'] as String,
    searchedAt: DateTime.parse(j['searchedAt'] as String).toLocal(),
    items: [for (final x in j['items'] as List) MarketItem.fromJson(x as Json)],
    range: j['referenceRange'] == null ? null : MarketRange.fromJson(j['referenceRange'] as Json),
  );
}

class MarketGroup {
  const MarketGroup(this.label, this.query);
  final String label;
  final String query;
}

class MarketConfig {
  const MarketConfig({this.groups = const [], this.marketplaces = const {}});
  final List<MarketGroup> groups;

  /// Mã sàn → tên, đúng thứ tự hiện trong nút Sàn.
  final Map<String, String> marketplaces;

  factory MarketConfig.fromJson(Json j) => MarketConfig(
    groups: [for (final g in j['groups'] as List) MarketGroup(g['label'] as String, g['query'] as String)],
    marketplaces: {for (final m in j['marketplaces'] as List) m['id'] as String: m['label'] as String},
  );
}

/// Từ khoá đã tìm (không có giá).
class RecentSearch {
  const RecentSearch(this.query, this.at);
  final String query;
  final DateTime at;

  factory RecentSearch.fromJson(Json j) =>
      RecentSearch(j['query'] as String, DateTime.parse(j['searchedAt'] as String).toLocal());
}

enum MarketSource { all, marketplace, shop }

/// Bộ lọc chạy trong app trên kết quả đã có, không gọi lại API.
class MarketFilter {
  const MarketFilter({
    this.source = MarketSource.all,
    this.marketplace,
    this.min,
    this.max,
    this.province,
    this.descending = false,
  });
  final MarketSource source;

  /// Chỉ dùng khi [source] = marketplace; null = mọi sàn.
  final String? marketplace;
  final int? min;
  final int? max;

  /// Chỉ hiện trên giao diện: nguồn giá không cho biết tiệm ở tỉnh nào nên chưa lọc được.
  final String? province;
  final bool descending;

  bool get isDefault =>
      source == MarketSource.all && marketplace == null && min == null && max == null && province == null && !descending;

  /// Đổi Nguồn thì nút Sàn về "Tất cả".
  MarketFilter withSource(MarketSource s) =>
      MarketFilter(source: s, min: min, max: max, province: province, descending: descending);
  MarketFilter withMarketplace(String? m) =>
      MarketFilter(source: source, marketplace: m, min: min, max: max, province: province, descending: descending);
  MarketFilter withPrice(int? min, int? max) =>
      MarketFilter(source: source, marketplace: marketplace, min: min, max: max, province: province, descending: descending);
  MarketFilter withProvince(String? p) =>
      MarketFilter(source: source, marketplace: marketplace, min: min, max: max, province: p, descending: descending);
  MarketFilter withDescending(bool d) =>
      MarketFilter(source: source, marketplace: marketplace, min: min, max: max, province: province, descending: d);

  /// Lọc theo giá shop ghi (không theo giá m²) rồi sắp xếp. Món chưa rõ đơn vị tách riêng, luôn nằm cuối.
  ({List<MarketItem> clear, List<MarketItem> unclear}) apply(List<MarketItem> items) {
    final hit = [
      for (final (i, x) in items.indexed)
        if (switch (source) {
              MarketSource.all => true,
              MarketSource.marketplace => x.isMarketplace && (marketplace == null || x.marketplace == marketplace),
              MarketSource.shop => !x.isMarketplace,
            } &&
            (min == null || x.priceVnd >= min!) &&
            (max == null || x.priceVnd <= max!))
          (i, x),
    ]..sort((a, b) {
        final c = a.$2.priceVnd.compareTo(b.$2.priceVnd) * (descending ? -1 : 1);
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
    return (
      clear: [for (final (_, x) in hit) if (x.unitClear) x],
      unclear: [for (final (_, x) in hit) if (!x.unitClear) x],
    );
  }
}

/// Tỉnh của thợ: tạm đặt cứng, sau này lấy từ hồ sơ.
const kMyProvince = 'Đà Nẵng';

/// 34 tỉnh thành sau sáp nhập.
const kProvinces = [
  'An Giang', 'Bắc Ninh', 'Cà Mau', 'Cao Bằng', 'Cần Thơ', 'Đà Nẵng', 'Đắk Lắk', 'Điện Biên', 'Đồng Nai', 'Đồng Tháp',
  'Gia Lai', 'Hà Nội', 'Hà Tĩnh', 'Hải Phòng', 'Huế', 'Hưng Yên', 'Khánh Hòa', 'Lai Châu', 'Lạng Sơn', 'Lào Cai',
  'Lâm Đồng', 'Nghệ An', 'Ninh Bình', 'Phú Thọ', 'Quảng Ngãi', 'Quảng Ninh', 'Quảng Trị', 'Sơn La', 'Tây Ninh',
  'Thái Nguyên', 'Thanh Hóa', 'TP. Hồ Chí Minh', 'Tuyên Quang', 'Vĩnh Long',
];

const _accents = {
  'a': 'àáảãạăằắẳẵặâầấẩẫậ', 'e': 'èéẻẽẹêềếểễệ', 'i': 'ìíỉĩị', 'o': 'òóỏõọôồốổỗộơờớởỡợ',
  'u': 'ùúủũụưừứửữự', 'y': 'ỳýỷỹỵ', 'd': 'đ',
};
final _plain = {
  for (final e in _accents.entries)
    for (final c in e.value.split('')) c: e.key,
};

/// Chữ thường, bỏ dấu, để tìm "hue" ra Huế, "da nang" ra Đà Nẵng.
String foldVi(String s) => s
    .toLowerCase()
    .split('')
    .map((c) => _plain[c] ?? c)
    .join()
    .replaceAll(RegExp('[̀-ͯ]'), '')
    .replaceAll(RegExp(r'[.\s]+'), ' ')
    .trim();

/// Tỉnh khớp chữ đang gõ; tỉnh của thợ đứng đầu.
List<String> searchProvinces(String q) {
  final k = foldVi(q);
  return [
    kMyProvince,
    ...kProvinces.where((p) => p != kMyProvince),
  ].where((p) => k.isEmpty || foldVi(p).contains(k)).toList();
}
