import '../../../core/network/api_client.dart';
import '../../../core/result/result.dart';
import '../domain/market.dart';

/// C8 "Thị trường" qua gateway (/v1/market/*). Khoá Serper nằm ở server.
class MarketRepository {
  MarketRepository(this._api);
  final ApiClient _api;

  Future<Result<MarketConfig>> config() =>
      _api.get('/v1/market/config', (j) => MarketConfig.fromJson(j as Map<String, dynamic>));

  Future<Result<List<RecentSearch>>> recent() => _api.get(
    '/v1/market/recent',
    (j) => [for (final x in j['items'] as List) RecentSearch.fromJson(x as Map<String, dynamic>)],
  );

  /// Mỗi lần gọi là 1 lần tra giá mới (tốn lượt): chỉ gọi khi thợ bấm Tìm.
  Future<Result<MarketResult>> search(String q) =>
      _api.post('/v1/market/search', {'q': q}, (j) => MarketResult.fromJson(j as Map<String, dynamic>));
}
