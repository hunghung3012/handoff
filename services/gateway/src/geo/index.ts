import type { Config } from '../config.js';
import { createCachedProvider } from './cached.js';
import { createMapboxProvider } from './mapbox.js';
import { createNominatimProvider } from './nominatim.js';
import type { GeoProvider } from './provider.js';

export type { GeoProvider, LatLng } from './provider.js';
export * from './place.js';

/** Có MAPBOX_TOKEN → Mapbox; không có → Nominatim (chỉ dev). Luôn bọc cache. ADR-0008. */
export function createGeoProvider(config: Config): GeoProvider {
  const opts = { country: config.GEO_COUNTRY, language: config.GEO_LANGUAGE };
  const inner = config.MAPBOX_TOKEN
    ? createMapboxProvider(config.MAPBOX_TOKEN, opts)
    : createNominatimProvider(config.GEOCODER_USER_AGENT, opts);
  return createCachedProvider(inner, { ttlMs: config.GEO_CACHE_TTL_S * 1000, maxEntries: config.GEO_CACHE_MAX });
}
