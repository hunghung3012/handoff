import { getJson, type FetchFn } from './http.js';
import type { GeoHit } from './place.js';
import type { GeoOptions, GeoProvider } from './provider.js';

/** Mapbox Geocoding API v6. Token ở server (MAPBOX_TOKEN), không gửi ra app. */
export function createMapboxProvider(token: string, opts: GeoOptions, fetchImpl: FetchFn = fetch): GeoProvider {
  const base = 'https://api.mapbox.com/search/geocode/v6';
  const toHit = (f: any): GeoHit => ({
    lat: f.geometry.coordinates[1],
    lng: f.geometry.coordinates[0],
    addressText: f.properties.full_address ?? f.properties.name,
    ...(f.properties.mapbox_id ? { placeId: String(f.properties.mapbox_id) } : {}),
    provider: 'mapbox',
  });
  const url = (path: string, params: Record<string, string | number | undefined>) => {
    const u = new URL(`${base}/${path}`);
    for (const [k, v] of Object.entries({ ...params, country: opts.country, language: opts.language, access_token: token })) {
      if (v !== undefined && v !== '') u.searchParams.set(k, String(v));
    }
    return u;
  };
  return {
    name: 'mapbox',
    async reverse({ lat, lng }) {
      const j = await getJson(fetchImpl, url('reverse', { latitude: lat, longitude: lng, limit: 1 }));
      // Giữ đúng điểm người dùng chọn; chỉ lấy địa chỉ của điểm gần nhất.
      return j.features?.[0] ? { ...toHit(j.features[0]), lat, lng } : null;
    },
    async search(q, { near, limit = 5 } = {}) {
      const j = await getJson(fetchImpl, url('forward', { q, limit, proximity: near ? `${near.lng},${near.lat}` : undefined }));
      return (j.features ?? []).map(toHit);
    },
  };
}
