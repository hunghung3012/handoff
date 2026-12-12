import { AppError } from '../shared/errors.js';
import { getJson, type FetchFn } from './http.js';
import type { GeoHit } from './place.js';
import type { GeoOptions, GeoProvider } from './provider.js';

/**
 * Nominatim (OpenStreetMap): chỉ cho dev khi chưa có token Mapbox, không dùng production.
 * Theo chính sách sử dụng: User-Agent riêng, tối đa 1 request/giây (xếp hàng). Cache ở lớp createCachedProvider.
 */
export function createNominatimProvider(
  userAgent: string,
  opts: GeoOptions,
  fetchImpl: FetchFn = fetch,
  minIntervalMs = 1000,
): GeoProvider {
  const base = 'https://nominatim.openstreetmap.org';
  let last = 0;
  let queue: Promise<unknown> = Promise.resolve();
  const throttled = (u: URL): Promise<any> => {
    const run = queue.then(async () => {
      const wait = last + minIntervalMs - Date.now();
      if (wait > 0) await new Promise((r) => setTimeout(r, wait));
      last = Date.now();
      return getJson(fetchImpl, u, { 'user-agent': userAgent, 'accept-language': opts.language });
    });
    queue = run.catch(() => undefined);
    return run;
  };
  const toHit = (x: any): GeoHit => ({
    lat: Number(x.lat),
    lng: Number(x.lon),
    addressText: x.display_name,
    ...(x.place_id !== undefined ? { placeId: `osm:${x.place_id}` } : {}),
    provider: 'nominatim',
  });
  return {
    name: 'nominatim',
    async reverse({ lat, lng }) {
      const u = new URL(`${base}/reverse`);
      u.search = new URLSearchParams({ format: 'jsonv2', lat: String(lat), lon: String(lng), zoom: '18' }).toString();
      const j = await throttled(u);
      return j?.display_name ? { ...toHit(j), lat, lng } : null;
    },
    async search(q, { near, limit = 5 } = {}) {
      const u = new URL(`${base}/search`);
      const p = new URLSearchParams({ format: 'jsonv2', countrycodes: opts.country, limit: String(limit), q });
      // Nominatim không có proximity: ưu tiên (không giới hạn) khung ~±0,5° quanh điểm gần.
      if (near) p.set('viewbox', [near.lng - 0.5, near.lat + 0.5, near.lng + 0.5, near.lat - 0.5].join(','));
      u.search = p.toString();
      const j = await throttled(u);
      if (!Array.isArray(j)) throw new AppError('UPSTREAM_ERROR', 'Nominatim trả dữ liệu không đúng dạng');
      return j.map(toHit);
    },
  };
}
