import { AppError } from '../shared/errors.js';
import type { MarketHit, MarketPriceProvider } from './market-price.js';

export type FetchFn = typeof fetch;

const str = (v: unknown) => (typeof v === 'string' && v.trim() ? v.trim() : null);

/** "320.000 ₫" → 320000. Không phải tiền Việt hoặc không có số → null. Khoảng giá "a ₫ – b ₫" → lấy số đầu. */
export function parseVnd(v: unknown): number | null {
  const s = str(v);
  if (!s || !/₫|đ|vnd/i.test(s)) return null;
  const m = /\d[\d.,\s ]*/.exec(s);
  if (!m) return null;
  const n = Number(m[0].trim().replace(/[.,]\d{2}$/, '').replace(/\D/g, ''));
  return Number.isSafeInteger(n) && n > 0 ? n : null;
}

/** 1 mục `shopping[]` → MarketHit; thiếu tên hoặc giá thì bỏ. Ảnh chỉ nhận https (bỏ data: rất dài). */
export function toMarketHit(p: any): MarketHit | null {
  const title = str(p?.title);
  const priceVnd = parseVnd(p?.price);
  if (!title || priceVnd === null) return null;
  const img = str(p.imageUrl);
  return { title: title.slice(0, 500), priceVnd, seller: (str(p.source) ?? '').slice(0, 200), imageUrl: img?.startsWith('https://') ? img : null };
}

/** Serper Shopping: 40 kết quả = 2 lượt / lần tìm. Key ở server (SERPER_API_KEY), không gửi ra app. */
export function createSerperShopping(
  opts: { apiKey: string; country: string; language: string },
  fetchImpl: FetchFn = fetch,
): MarketPriceProvider {
  return {
    name: 'serper',
    async search(q) {
      let res: Response;
      try {
        res = await fetchImpl('https://google.serper.dev/shopping', {
          method: 'POST',
          headers: { 'X-API-KEY': opts.apiKey, 'Content-Type': 'application/json' },
          body: JSON.stringify({ q, gl: opts.country, hl: opts.language, num: 40 }),
          signal: AbortSignal.timeout(15_000),
        });
      } catch (e) {
        const why = (e as Error).name === 'TimeoutError' ? 'quá 15 giây không trả lời' : 'lỗi mạng';
        throw new AppError('UPSTREAM_ERROR', `Không tra được giá thị trường: ${why}`);
      }
      if (res.status === 401 || res.status === 403) {
        throw new AppError('UPSTREAM_ERROR', `Serper từ chối key (${res.status}): kiểm tra SERPER_API_KEY`);
      }
      if (res.status === 429) throw new AppError('RATE_LIMITED', 'Đang tra giá quá nhiều, thử lại sau ít giây');
      if (!res.ok) {
        const msg = await res.json().then((j: any) => str(j?.message)).catch(() => null);
        if (msg && /credit/i.test(msg)) throw new AppError('UPSTREAM_ERROR', 'Đã hết lượt tra giá thị trường (Serper)');
        throw new AppError('UPSTREAM_ERROR', `Serper trả ${res.status}${msg ? `: ${msg}` : ''}`);
      }
      const j: any = await res.json().catch(() => null);
      if (!j || typeof j !== 'object') throw new AppError('UPSTREAM_ERROR', 'Serper trả dữ liệu không đọc được');
      return (Array.isArray(j.shopping) ? j.shopping : []).map(toMarketHit).filter((h: MarketHit | null): h is MarketHit => h !== null);
    },
  };
}
