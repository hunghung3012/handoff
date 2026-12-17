import { AppError } from '../shared/errors.js';
import type { ShopHit, ShopSearchProvider } from './shop-search.js';

export type FetchFn = typeof fetch;

export interface SerperOptions {
  apiKey: string;
  /** Mã quốc gia Google (gl), mặc định 'vn'. */
  country: string;
  /** Ngôn ngữ kết quả (hl), mặc định 'vi'. */
  language: string;
  /** Mức zoom bản đồ Google khi tìm quanh điểm: 14 ≈ bán kính vài km. */
  zoom: number;
}

const str = (v: unknown) => (typeof v === 'string' && v.trim() ? v.trim() : null);

/** 1 mục `places[]` của Serper /maps → ShopHit; thiếu toạ độ hoặc tên thì bỏ. */
export function toShopHit(p: any): ShopHit | null {
  const lat = Number(p?.latitude);
  const lng = Number(p?.longitude);
  const name = str(p?.title);
  if (!name || !Number.isFinite(lat) || !Number.isFinite(lng)) return null;
  const address = str(p.address) ?? '';
  const hours = p.openingHours && typeof p.openingHours === 'object'
    ? Object.fromEntries(Object.entries(p.openingHours).filter(([, v]) => typeof v === 'string')) as Record<string, string>
    : null;
  const rating = Number(p.rating);
  const cid = /^\d+$/.test(String(p.cid ?? '')) ? String(p.cid) : null;
  return {
    id: str(p.placeId) ?? (cid ? `cid:${cid}` : `name:${name.toLowerCase()}|${address.toLowerCase()}`),
    cid,
    name,
    address,
    lat,
    lng,
    rating: Number.isFinite(rating) && rating > 0 ? rating : null,
    ratingCount: Number.isInteger(p.ratingCount) ? p.ratingCount : 0,
    phone: str(p.phoneNumber),
    website: str(p.website),
    category: str(p.type),
    openingHours: hours && Object.keys(hours).length ? hours : null,
    thumbnailUrl: str(p.thumbnailUrl),
  };
}

/**
 * Serper (https://serper.dev): kết quả Google Maps qua API, 1 lượt / lần gọi. Key ở server (SERPER_API_KEY),
 * không gửi ra app. Tìm quanh điểm bằng tham số `ll=@lat,lng,<zoom>z`.
 */
export function createSerperShopSearch(opts: SerperOptions, fetchImpl: FetchFn = fetch): ShopSearchProvider {
  return {
    name: 'serper',
    async nearby(q, { lat, lng }) {
      const body = { q, ll: `@${lat},${lng},${opts.zoom}z`, gl: opts.country, hl: opts.language };
      let res: Response;
      try {
        res = await fetchImpl('https://google.serper.dev/maps', {
          method: 'POST',
          headers: { 'X-API-KEY': opts.apiKey, 'Content-Type': 'application/json' },
          body: JSON.stringify(body),
          signal: AbortSignal.timeout(15_000),
        });
      } catch (e) {
        const why = (e as Error).name === 'TimeoutError' ? 'quá 15 giây không trả lời' : (e as Error).message;
        throw new AppError('UPSTREAM_ERROR', `Không gọi được Serper: ${why}`);
      }
      if (res.status === 401 || res.status === 403) {
        throw new AppError('UPSTREAM_ERROR', `Serper từ chối key (${res.status}): kiểm tra SERPER_API_KEY`);
      }
      if (res.status === 429) throw new AppError('RATE_LIMITED', 'Serper đang giới hạn tần suất, thử lại sau ít giây');
      if (!res.ok) {
        // Serper trả {message} khi hết lượt / tham số sai.
        const msg = await res.json().then((j: any) => str(j?.message)).catch(() => null);
        throw new AppError('UPSTREAM_ERROR', `Serper trả ${res.status}${msg ? `: ${msg}` : ''}`);
      }
      const j: any = await res.json();
      return (Array.isArray(j?.places) ? j.places : []).map(toShopHit).filter((h: ShopHit | null): h is ShopHit => h !== null);
    },
  };
}
