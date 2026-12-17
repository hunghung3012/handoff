import type { Config } from '../config.js';
import { createSerperShopSearch } from './serper.js';
import { createCachedShopSearch, type ShopSearchProvider } from './shop-search.js';

export * from './shop-search.js';
export * from './hours.js';

/** Có SERPER_API_KEY → Serper bọc cache; không có → null (API tìm cửa hàng báo chưa cấu hình). */
export function createShopSearch(config: Config): ShopSearchProvider | null {
  if (!config.SERPER_API_KEY) return null;
  const inner = createSerperShopSearch({
    apiKey: config.SERPER_API_KEY,
    country: config.GEO_COUNTRY.split(',')[0]!.trim(),
    language: config.GEO_LANGUAGE,
    zoom: config.SHOP_SEARCH_ZOOM,
  });
  return createCachedShopSearch(inner, { ttlMs: config.SHOP_SEARCH_CACHE_TTL_S * 1000, maxEntries: config.SHOP_SEARCH_CACHE_MAX });
}
