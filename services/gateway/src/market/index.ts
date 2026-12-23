import type { Config } from '../config.js';
import type { MarketPriceProvider } from './market-price.js';
import { createSerperShopping } from './serper-shopping.js';

export * from './market-price.js';

/** Có SERPER_API_KEY → Serper Shopping (không cache); không có → null (API báo chưa cấu hình). */
export function createMarketPrices(config: Config): MarketPriceProvider | null {
  if (!config.SERPER_API_KEY) return null;
  return createSerperShopping({
    apiKey: config.SERPER_API_KEY,
    country: config.GEO_COUNTRY.split(',')[0]!.trim(),
    language: config.GEO_LANGUAGE,
  });
}
