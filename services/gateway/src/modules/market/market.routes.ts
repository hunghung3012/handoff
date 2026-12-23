import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { camelize } from '../../shared/case.js';
import { AppError } from '../../shared/errors.js';
import { createRateLimiter } from '../../shared/rate-limit.js';
import { fold } from '../../shared/text.js';

const Id = z.string().regex(/^[a-z0-9-]{1,40}$/);
const ConfigFile = z.object({
  version: z.literal(1),
  /** Nhóm phổ biến: bấm = tìm bằng `query` (từ khoá đã thử). */
  groups: z.array(z.object({ id: Id, label: z.string().trim().min(1).max(40), query: z.string().trim().min(2).max(100) })).max(12),
  /** Sàn TMĐT nhận theo tên nơi bán; `filter` = hiện trong nút Sàn. */
  marketplaces: z.array(z.object({
    id: Id, label: z.string().trim().min(1).max(40), match: z.array(z.string().trim().min(2)).min(1), filter: z.boolean().default(false),
  })).max(30),
  /** Nhóm vật liệu chọn sẵn khi lưu: regex trên tên món đã bỏ dấu, lấy dòng khớp đầu tiên; không khớp → "khac". */
  categories: z.array(z.object({
    match: z.string().min(2).max(200).refine((s) => { try { return Boolean(new RegExp(s)); } catch { return false; } }, 'regex sai'),
    category: z.string().regex(/^[a-z0-9-]{1,60}$/),
  })).max(60).default([]),
});
type MarketConfig = z.infer<typeof ConfigFile>;

const Search = z.object({ q: z.string().trim().min(2, 'Gõ ít nhất 2 chữ').max(100) });

interface Analysis {
  items: { id: string; soldBy: string | null; unitClear: boolean; spec: string | null; pricePerM2: number | null; unitPrices: Record<string, number> }[];
  referenceRange: { min: number; max: number; soldBy: string; spec: string; sellers: number } | null;
}

/** Đọc file mỗi lần gọi: sửa từ khoá là có hiệu lực, không cần khởi động lại. */
async function loadConfig(file: string): Promise<MarketConfig> {
  let raw: unknown;
  try {
    raw = JSON.parse(await readFile(resolve(file), 'utf8'));
  } catch (e) {
    throw new AppError('INTERNAL', `Không đọc được file cấu hình Thị trường ${file}: ${(e as Error).message}`);
  }
  const parsed = ConfigFile.safeParse(raw);
  if (!parsed.success) throw new AppError('INTERNAL', `File cấu hình Thị trường ${file} sai định dạng: ${parsed.error.issues[0]?.message}`);
  return parsed.data;
}

/**
 * C8 "Thị trường" (chỉ thợ): giá tham khảo trên mạng. Mỗi POST /search = đúng 1 lần gọi nguồn giá, không cache (ADR-0022).
 * Đơn vị, giá m² và khoảng giá do estimator tính (ADR-0002). Giá ở đây không có đường vào dự toán: thợ phải lưu vào Của tôi.
 */
export async function marketRoutes(app: FastifyInstance, { market, config, store, python }: Deps) {
  const limiter = createRateLimiter({
    limit: config.MARKET_SEARCH_RATE_PER_MIN, windowMs: 60_000, message: (s) => `Tra giá quá nhiều lần, thử lại sau ${s} giây`,
  });

  app.get('/v1/market/config', async (req) => {
    requireUser(req, 'contractor');
    const c = await loadConfig(config.MARKET_CONFIG_FILE);
    return {
      groups: c.groups,
      marketplaces: c.marketplaces.filter((m) => m.filter).map(({ id, label }) => ({ id, label })),
    };
  });

  /** Tìm gần đây: chỉ từ khoá + lúc tìm, không có giá. */
  app.get('/v1/market/recent', async (req) => {
    const u = requireUser(req, 'contractor');
    return { items: (await store.marketSearches.listRecent(u.uid)).map(({ query, searchedAt }) => ({ query, searchedAt })) };
  });

  // POST: mỗi lần gọi tốn lượt và phải ra giá mới, nên không để app hay proxy cache như GET.
  app.post('/v1/market/search', async (req) => {
    const u = requireUser(req, 'contractor');
    const q = Search.parse(req.body).q.replace(/\s+/g, ' ');
    const { marketplaces, categories } = await loadConfig(config.MARKET_CONFIG_FILE);
    const rules = categories.map((c) => ({ re: new RegExp(c.match), category: c.category }));
    if (!market) throw new AppError('UPSTREAM_ERROR', 'Chưa cấu hình tra giá thị trường: thiếu SERPER_API_KEY ở gateway');
    limiter.hit(u.uid);

    const hits = await market.search(q);
    const searchedAt = new Date().toISOString();
    const rows = hits.map((h, i) => ({ id: String(i + 1), ...h }));
    const analysis = camelize<Analysis>(await python.marketAnalyze({
      items: rows.map((r) => ({ id: r.id, title: r.title, price_vnd: r.priceVnd, seller: r.seller })),
    }));
    const byId = new Map(analysis.items.map((a) => [a.id, a]));
    await store.marketSearches.record(u.uid, q, searchedAt);

    return {
      query: q,
      searchedAt,
      items: rows.map((r) => {
        const a = byId.get(r.id);
        // So theo đầu từ: "shopee.vn", "Lazada Vietnam" là sàn; "Notiki" không phải Tiki.
        const words = ` ${fold(r.seller).replace(/[^a-z0-9]+/g, ' ')}`;
        const mp = marketplaces.find((m) => m.match.some((k) => words.includes(` ${fold(k)}`)));
        const title = fold(r.title);
        return {
          ...r,
          category: rules.find((c) => c.re.test(title))?.category ?? 'khac',
          marketplace: mp ? mp.id : null,
          soldBy: a?.soldBy ?? null,
          unitClear: a?.unitClear ?? false,
          spec: a?.spec ?? null,
          pricePerM2: a?.pricePerM2 ?? null,
          unitPrices: a?.unitPrices ?? {},
        };
      }),
      referenceRange: analysis.referenceRange,
    };
  });
}
