import 'package:equatable/equatable.dart';

typedef Json = Map<String, dynamic>;

/// Khoảng giá thấp / giữa / cao (đồng), do estimator tính.
class PriceRange extends Equatable {
  const PriceRange(this.min, this.median, this.max);
  final int min;
  final int median;
  final int max;

  static PriceRange? tryParse(Object? j) => j is Map
      ? PriceRange((j['min'] as num).toInt(), (j['median'] as num? ?? j['min'] as num).toInt(), (j['max'] as num).toInt())
      : null;

  @override
  List<Object?> get props => [min, median, max];
}

/// C1: nhóm vật liệu + bộ lọc của nhóm.
class MaterialCategory extends Equatable {
  const MaterialCategory({
    required this.id,
    required this.name,
    required this.unit,
    this.resourceId,
    this.resourceName,
    this.brands = const [],
    this.sizes = const [],
    this.groupPrice,
    this.keepUnit = false,
    this.count = 1,
  });

  final String id;
  final String name;
  final String unit;

  /// Tài nguyên định mức mà nhóm thay giá; null = chỉ để xem.
  final String? resourceId;
  final String? resourceName;
  final List<String> brands;
  final List<String> sizes;

  /// Khoảng giá thấp/giữa/cao của tài nguyên (mốc so sánh).
  final PriceRange? groupPrice;

  /// C1 [3.1]: nhóm giữ đơn vị công bố (mỗi vật liệu 1 đơn vị riêng).
  final bool keepUnit;

  /// Số sản phẩm công bố ở khu vực đang xem.
  final int count;

  factory MaterialCategory.fromJson(Json j) => MaterialCategory(
        id: j['id'] as String,
        name: j['name'] as String,
        unit: j['unit'] as String,
        resourceId: j['resourceId'] as String?,
        resourceName: j['resourceName'] as String?,
        brands: [for (final b in (j['brands'] as List? ?? const [])) b as String],
        sizes: [for (final s in (j['sizes'] as List? ?? const [])) s as String],
        groupPrice: PriceRange.tryParse(j['groupPrice']),
        keepUnit: j['keepUnit'] as bool? ?? false,
        count: j['count'] as int? ?? 1,
      );

  @override
  List<Object?> get props => [id, name, unit, resourceId];
}

/// Một vật liệu: sản phẩm trong công bố giá, hoặc vật liệu thợ tự nhập ([custom]).
class MaterialItem extends Equatable {
  const MaterialItem({
    required this.id,
    required this.categoryId,
    required this.name,
    required this.unit,
    required this.custom,
    required this.selectable,
    required this.verified,
    required this.sourceLabel,
    this.category,
    this.brand,
    this.spec,
    this.sizeLabel,
    this.unitPrice,
    this.conversion,
    this.issues = const [],
    this.photoUrl,
    this.note,
    this.code,
    this.color,
    this.origin,
    this.supplier,
    this.quotedAt,
    this.updatedAt,
    this.createdAt,
    this.priceSource,
    this.importedVia,
    this.region,
  });

  final String id;
  final String categoryId;
  final String? category;
  final String name;
  final String? brand;
  final String? spec;
  final String? sizeLabel;
  final String unit;

  /// đ/[unit], chưa VAT. null: chưa quy đổi được đơn vị → không chọn được.
  final int? unitPrice;
  final bool custom;
  final bool selectable;
  final bool verified;

  /// "Công bố giá 03.02/2026/CBGVL-SXD, tr. 66" hoặc "Giá thợ nhập".
  final String sourceLabel;
  final String? conversion;
  final List<String> issues;
  final String? photoUrl;
  final String? note;

  /// Số 12: thuộc tính thêm của vật liệu thợ (null = không có).
  final String? code;
  final String? color;
  final String? origin;
  final String? supplier;

  /// Ngày báo giá YYYY-MM-DD.
  final String? quotedAt;
  final String? updatedAt;
  final String? createdAt;

  /// Nguồn giá: manual | document | user | catalog (vật liệu thợ).
  final String? priceSource;

  /// Cách vào danh mục: manual | template | ai.
  final String? importedVia;

  /// Khu vực của công bố giá (vật liệu Sở XD).
  final String? region;

  /// Sản phẩm công bố giá (từ /v1/catalog/materials).
  factory MaterialItem.fromJson(Json j) => MaterialItem(
        id: j['id'] as String,
        categoryId: j['categoryId'] as String,
        category: j['category'] as String?,
        name: j['name'] as String,
        brand: j['brand'] as String?,
        spec: j['spec'] as String?,
        sizeLabel: j['sizeLabel'] as String?,
        unit: j['unit'] as String,
        unitPrice: (j['unitPrice'] ?? j['unitPriceVnd']) as int?,
        custom: j['custom'] as bool? ?? false,
        selectable: j['selectable'] as bool? ?? false,
        verified: j['verified'] as bool? ?? false,
        sourceLabel: ((j['source'] as Map?)?['label'] as String?) ?? (j['custom'] == true ? 'Giá thợ nhập' : 'Công bố giá'),
        conversion: j['conversion'] as String?,
        issues: [for (final i in (j['issues'] as List? ?? const [])) i as String],
        photoUrl: j['photoUrl'] as String?,
        note: j['note'] as String?,
        code: j['code'] as String?,
        color: j['color'] as String?,
        origin: j['origin'] as String?,
        supplier: j['supplier'] as String?,
        quotedAt: j['quotedAt'] as String?,
        updatedAt: j['updatedAt'] as String?,
        createdAt: j['createdAt'] as String?,
        priceSource: j['priceSource'] as String?,
        importedVia: j['importedVia'] as String?,
        region: j['region'] as String?,
      );

  /// Gửi gateway khi lập dự toán: chỉ id (giá do server lấy).
  Json toRef() => custom ? {'contractorMaterialId': id} : {'materialId': id};

  String get subtitle => [brand, sizeLabel ?? spec].whereType<String>().where((s) => s.isNotEmpty).join(' · ');

  @override
  List<Object?> get props => [id, custom];
}

/// C6 [3]: giá cũ khi ngày báo giá hoặc ngày cập nhật đã quá 90 ngày.
const kStalePriceDays = 90;

/// C6 [4]: một mốc giá của vật liệu.
class PriceEntry {
  const PriceEntry({required this.unitPriceVnd, required this.priceSource, required this.via, required this.createdAt, this.quotedAt, this.supplier});
  final int unitPriceVnd;
  final String priceSource;
  final String via;
  final String createdAt;
  final String? quotedAt;
  final String? supplier;

  factory PriceEntry.fromJson(Json j) => PriceEntry(
    unitPriceVnd: j['unitPriceVnd'] as int,
    priceSource: j['priceSource'] as String,
    via: j['via'] as String,
    createdAt: j['createdAt'] as String,
    quotedAt: j['quotedAt'] as String?,
    supplier: j['supplier'] as String?,
  );
}

/// C6 [4]: dự toán đang dùng vật liệu.
class MaterialUsage {
  const MaterialUsage({required this.projectId, required this.projectName, required this.estimateId, required this.createdAt, this.estimateName});
  final String projectId;
  final String projectName;
  final String estimateId;
  final String? estimateName;
  final String createdAt;

  factory MaterialUsage.fromJson(Json j) => MaterialUsage(
    projectId: j['projectId'] as String,
    projectName: j['projectName'] as String,
    estimateId: j['estimateId'] as String,
    estimateName: j['estimateName'] as String?,
    createdAt: j['createdAt'] as String,
  );
}

/// C6 [4]: chi tiết vật liệu cùng lịch sử giá và dự toán.
class MaterialDetail {
  const MaterialDetail({required this.material, required this.priceHistory, required this.usedIn});
  final MaterialItem material;
  final List<PriceEntry> priceHistory;
  final List<MaterialUsage> usedIn;

  factory MaterialDetail.fromJson(Json j) => MaterialDetail(
    material: MaterialItem.fromJson(j['material'] as Json),
    priceHistory: [for (final p in j['priceHistory'] as List) PriceEntry.fromJson(p as Json)],
    usedIn: [for (final u in j['usedIn'] as List) MaterialUsage.fromJson(u as Json)],
  );
}

/// C6 [3]: kiểm tra tuổi giá theo ngày tham chiếu.
bool isStalePrice(MaterialItem item, {DateTime? now}) {
  final date = DateTime.tryParse(item.quotedAt ?? item.updatedAt ?? item.createdAt ?? '');
  if (date == null) return false;
  final today = now ?? DateTime.now();
  final day = DateTime.utc(today.year, today.month, today.day);
  final quotedDay = DateTime.utc(date.year, date.month, date.day);
  return day.difference(quotedDay).inDays > kStalePriceDays;
}

/// Một trang kết quả tìm kiếm: sản phẩm công bố (phân trang) + vật liệu của thợ khớp bộ lọc.
class MaterialSearchResult {
  const MaterialSearchResult({required this.items, required this.mine, required this.total, required this.page, this.document});
  final List<MaterialItem> items;
  final List<MaterialItem> mine;
  final int total;
  final int page;

  /// Văn bản công bố giá của khu vực (tiêu đề, số, ngày).
  final Json? document;
}

/// C1 [3.3]: 3 khu vực có công bố giá, Đà Nẵng trước.
const priceRegions = {'da-nang': 'Đà Nẵng', 'ha-noi': 'Hà Nội', 'ho-chi-minh': 'TP.HCM'};

/// "23514/SXD-QLCL, 10/12/2026" từ văn bản công bố.
String publishedDocLabel(Json? d) {
  if (d == null) return '';
  final day = DateTime.tryParse(d['issuedOn'] as String? ?? '');
  return [d['docNo'] ?? d['title'], if (day != null) '${day.day}/${day.month}/${day.year}'].whereType<Object>().join(', ');
}

/// Bộ lọc màn chọn vật liệu.
class MaterialFilter extends Equatable {
  const MaterialFilter({this.q, this.category, this.brand, this.size, this.min, this.max, this.resourceId, this.region});
  final String? q;
  final String? category;
  final String? brand;
  final String? size;
  final int? min;
  final int? max;
  final String? resourceId;
  final String? region;

  MaterialFilter copyWith({
    String? Function()? q,
    String? Function()? category,
    String? Function()? brand,
    String? Function()? size,
    int? Function()? min,
    int? Function()? max,
  }) =>
      MaterialFilter(
        q: q != null ? q() : this.q,
        category: category != null ? category() : this.category,
        brand: brand != null ? brand() : this.brand,
        size: size != null ? size() : this.size,
        min: min != null ? min() : this.min,
        max: max != null ? max() : this.max,
        resourceId: resourceId,
        region: region,
      );

  Map<String, String> toQuery() => {
        if (q != null && q!.trim().isNotEmpty) 'q': q!.trim(),
        'category': ?category,
        'brand': ?brand,
        'size': ?size,
        if (min != null) 'min': '$min',
        if (max != null) 'max': '$max',
        'resourceId': ?resourceId,
        'region': ?region,
      };

  @override
  List<Object?> get props => [q, category, brand, size, min, max, resourceId, region];
}
