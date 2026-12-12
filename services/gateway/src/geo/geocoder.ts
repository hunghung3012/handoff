import { AppError } from '../shared/errors.js';

export interface Place {
  lat: number;
  lng: number;
  /** Địa chỉ dạng chữ để hiển thị / lưu vào dự án. */
  address: string;
}

/**
 * Dò địa chỉ ↔ toạ độ (chọn địa chỉ dự án trên bản đồ). App gọi qua gateway để token Mapbox (nếu bí mật)
 * không nằm trong app và để tuân thủ giới hạn của Nominatim ở một chỗ.
 */
export interface Geocoder {
  readonly provider: 'mapbox' | 'nominatim' | 'fake';
  reverse(lat: number, lng: number): Promise<Place | null>;
  search(q: string, near?: { lat: number; lng: number }): Promise<Place[]>;
}

type FetchFn = typeof fetch;

async function getJson(fetchImpl: FetchFn, url: string, headers: Record<string, string> = {}) {
  let res: Response;
  try {
    res = await fetchImpl(url, { headers, signal: AbortSignal.timeout(10_000) });
  } catch (e) {
    const code = ((e as Error & { cause?: { code?: string } }).cause?.code) ?? '';
    const why = code === 'ENOTFOUND'
      ? `không phân giải được tên miền ${new URL(url).host} (DNS mạng đang chặn?)`
      : (e as Error).message;
    throw new AppError('UPSTREAM_ERROR', `Không gọi được dịch vụ bản đồ: ${why}`);
  }
  if (!res.ok) throw new AppError('UPSTREAM_ERROR', `Dịch vụ bản đồ trả ${res.status}`);
  return res.json() as Promise<any>;
}

/** Mapbox Geocoding v6 (token đọc từ env MAPBOX_TOKEN ở server). */
export function createMapboxGeocoder(token: string, fetchImpl: FetchFn = fetch): Geocoder {
  const base = 'https://api.mapbox.com/search/geocode/v6';
  const toPlace = (f: any): Place => ({
    lat: f.geometry.coordinates[1],
    lng: f.geometry.coordinates[0],
    address: f.properties.full_address ?? f.properties.name,
  });
  return {
    provider: 'mapbox',
    async reverse(lat, lng) {
      const j = await getJson(fetchImpl, `${base}/reverse?longitude=${lng}&latitude=${lat}&language=vi&limit=1&access_token=${encodeURIComponent(token)}`);
      return j.features?.[0] ? { ...toPlace(j.features[0]), lat, lng } : null;
    },
    async search(q, near) {
      const prox = near ? `&proximity=${near.lng},${near.lat}` : '';
      const j = await getJson(fetchImpl, `${base}/forward?q=${encodeURIComponent(q)}&country=vn&language=vi&limit=5${prox}&access_token=${encodeURIComponent(token)}`);
      return (j.features ?? []).map(toPlace);
    },
  };
}

/**
 * Nominatim (OpenStreetMap), chỉ dùng khi dev chưa có token Mapbox. Theo chính sách sử dụng:
 * User-Agent riêng, tối đa 1 request/giây (xếp hàng), có cache, không dùng cho production.
 */
export function createNominatimGeocoder(userAgent: string, fetchImpl: FetchFn = fetch, minIntervalMs = 1000): Geocoder {
  const base = 'https://nominatim.openstreetmap.org';
  const cache = new Map<string, unknown>();
  let last = 0;
  let queue = Promise.resolve();
  function throttled<T>(key: string, url: string): Promise<T> {
    if (cache.has(key)) return Promise.resolve(cache.get(key) as T);
    const run = queue.then(async () => {
      const wait = last + minIntervalMs - Date.now();
      if (wait > 0) await new Promise((r) => setTimeout(r, wait));
      last = Date.now();
      const j = await getJson(fetchImpl, url, { 'user-agent': userAgent, 'accept-language': 'vi' });
      cache.set(key, j);
      return j as T;
    });
    queue = run.then(() => undefined, () => undefined);
    return run;
  }
  return {
    provider: 'nominatim',
    async reverse(lat, lng) {
      // Làm tròn ~1 m để cache trúng khi ghim xê dịch rất nhỏ.
      const la = lat.toFixed(5), lo = lng.toFixed(5);
      const j = await throttled<any>(`r:${la},${lo}`, `${base}/reverse?format=jsonv2&lat=${la}&lon=${lo}&zoom=18`);
      return j?.display_name ? { lat, lng, address: j.display_name } : null;
    },
    async search(q) {
      const j = await throttled<any[]>(`s:${q}`, `${base}/search?format=jsonv2&countrycodes=vn&limit=5&q=${encodeURIComponent(q)}`);
      return (j ?? []).map((x) => ({ lat: Number(x.lat), lng: Number(x.lon), address: x.display_name }));
    },
  };
}
