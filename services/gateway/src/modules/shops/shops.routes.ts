import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { createRateLimiter } from '../../shared/rate-limit.js';
import { distanceKm, normalizeHours, type ShopHit } from '../../shops/index.js';
import type { SavedShop } from '../../store/types.js';

const Keyword = z.object({
  id: z.string().regex(/^[a-z0-9-]{1,40}$/),
  label: z.string().trim().min(1).max(60),
  query: z.string().trim().min(2).max(100),
  /** App tick sẵn từ khoá này khi mở tab (mỗi từ khoá tick = 1 lượt Serper ở khu vực mới). */
  default: z.boolean().default(false),
  /** Nhóm vật liệu (catalog) chọn sẵn khi "Nhập vật liệu" từ tiệm tìm ra bằng từ khoá này. */
  category: z.string().regex(/^[a-z0-9-]{1,60}$/).optional(),
});
const KeywordsFile = z.object({ version: z.literal(1), keywords: z.array(Keyword).min(1).max(30) });
export type ShopKeyword = z.infer<typeof Keyword>;

const MAX_QUERIES = 20;
/** Query lặp lại (?extra=a&extra=b) ra mảng, 1 lần ra chuỗi: chuẩn hoá về mảng. */
const many = <T extends z.ZodTypeAny>(item: T) =>
  z.preprocess((v) => (v === undefined ? [] : Array.isArray(v) ? v : [v]), z.array(item));
const Search = z
  .object({
    lat: z.coerce.number().min(-90).max(90),
    lng: z.coerce.number().min(-180).max(180),
    /** id từ khoá trong file, phân cách dấu phẩy (mặc định app gửi tất cả, người dùng bỏ tick bớt). */
    keywords: z
      .string()
      .default('')
      .transform((s) => s.split(',').map((x) => x.trim()).filter(Boolean))
      .pipe(z.array(z.string()).max(30)),
    /** Từ khoá người dùng tự gõ thêm, mỗi từ 1 tham số `extra`. */
    extra: many(z.string().trim().min(2).max(100)).pipe(z.array(z.string()).max(5)),
  })
  .refine((b) => b.keywords.length + b.extra.length > 0, 'Chọn hoặc gõ ít nhất 1 từ khoá');

const opt = (max: number) => z.string().trim().max(max).optional().transform((v) => v || undefined);
/** Bản chụp 1 cửa hàng (lấy từ kết quả /v1/shops/search) để lưu vào "Đại lý đã lưu". */
const SaveShop = z.object({
  provider: z.string().regex(/^[a-z]{1,20}$/).default('serper'),
  placeKey: z.string().trim().min(1).max(300),
  cid: z.string().regex(/^\d{1,30}$/).optional(),
  name: z.string().trim().min(1).max(200),
  address: z.string().trim().max(300).default(''),
  lat: z.number().min(-90).max(90),
  lng: z.number().min(-180).max(180),
  phone: opt(40),
  website: opt(500),
  category: opt(120),
  rating: z.number().min(0).max(5).optional(),
  ratingCount: z.number().int().min(0).default(0),
  /** Giờ mở cửa nguyên văn Google ("Thứ Hai" → "07:00–17:30"), để tab Đã lưu vẫn biết đang mở / đóng. */
  openingHours: z
    .record(z.string().max(30), z.string().max(80))
    .refine((r) => Object.keys(r).length <= 14, 'Tối đa 14 dòng giờ')
    .optional(),
  note: z.string().trim().max(500).optional(),
});
const NotePatch = z.object({ note: z.string().trim().max(500) });

const withHours = (s: SavedShop, now = new Date()) => ({ ...s, ...normalizeHours(s.openingHours, now) });

/** Đọc file từ khoá mỗi lần gọi: sửa file là có hiệu lực, không cần khởi động lại. File sai → lỗi rõ ràng. */
async function loadKeywords(file: string): Promise<ShopKeyword[]> {
  let raw: unknown;
  try {
    raw = JSON.parse(await readFile(resolve(file), 'utf8'));
  } catch (e) {
    throw new AppError('INTERNAL', `Không đọc được file từ khoá ${file}: ${(e as Error).message}`);
  }
  const parsed = KeywordsFile.safeParse(raw);
  if (!parsed.success) throw new AppError('INTERNAL', `File từ khoá ${file} sai định dạng: ${parsed.error.issues[0]?.message}`);
  const ids = new Set<string>();
  for (const k of parsed.data.keywords) {
    if (ids.has(k.id)) throw new AppError('INTERNAL', `File từ khoá ${file} trùng id "${k.id}"`);
    ids.add(k.id);
  }
  return parsed.data.keywords;
}

/**
 * C7 tìm cửa hàng vật tư quanh 1 điểm (chỉ thợ). Mỗi từ khoá = 1 lần gọi Serper (có cache 24 giờ theo khu vực ~1 km).
 * Gộp trùng giữa các từ khoá, tự tính khoảng cách haversine từ đúng tâm đã chọn và sắp gần → xa
 * (thứ tự của Google ưu tiên độ nổi tiếng, không theo khoảng cách). docs/03-services/gateway.md#tìm-cửa-hàng.
 */
export async function shopsRoutes(app: FastifyInstance, { shops, config, store }: Deps) {
  const limiter = createRateLimiter({ limit: config.SHOP_SEARCH_RATE_PER_MIN, windowMs: 60_000 });

  app.get('/v1/shops/keywords', async (req) => {
    requireUser(req, 'contractor');
    return { items: await loadKeywords(config.SHOP_KEYWORDS_FILE) };
  });

  // GET: chỉ đọc (không xoá cache đọc của app như các lệnh ghi).
  app.get('/v1/shops/search', async (req) => {
    const u = requireUser(req, 'contractor');
    const body = Search.parse(req.query);
    const all = await loadKeywords(config.SHOP_KEYWORDS_FILE);
    const byId = new Map(all.map((k) => [k.id, k]));
    const unknown = body.keywords.filter((id) => !byId.has(id));
    if (unknown.length) throw new AppError('VALIDATION_ERROR', `Từ khoá không có trong danh sách: ${unknown.join(', ')}`);

    // Mỗi câu tìm 1 lần (trùng câu thì gộp nhãn).
    const queries = new Map<string, string[]>();
    const add = (query: string, label: string) => {
      const q = query.trim().replace(/\s+/g, ' ');
      const key = q.toLowerCase();
      queries.set(key, [...(queries.get(key) ?? [q]), label]);
    };
    for (const id of new Set(body.keywords)) add(byId.get(id)!.query, byId.get(id)!.label);
    for (const x of body.extra) add(x, x.trim());
    if (queries.size > MAX_QUERIES) throw new AppError('VALIDATION_ERROR', `Tối đa ${MAX_QUERIES} từ khoá mỗi lần tìm`);
    if (!shops) throw new AppError('UPSTREAM_ERROR', 'Chưa cấu hình tìm cửa hàng: thiếu SERPER_API_KEY ở gateway');
    limiter.hit(u.uid);

    const center = { lat: body.lat, lng: body.lng };
    const runs = await Promise.allSettled(
      [...queries.values()].map(async ([q, ...labels]) => ({ labels, hits: await shops.nearby(q!, center) })),
    );
    const failed: { query: string; labels: string[]; message: string }[] = [];
    const merged = new Map<string, ShopHit & { matched: string[] }>();
    [...queries.values()].forEach(([q, ...labels], i) => {
      const r = runs[i]!;
      if (r.status === 'rejected') {
        failed.push({ query: q!, labels, message: (r.reason as Error).message });
        return;
      }
      for (const h of r.value.hits) {
        const prev = merged.get(h.id);
        if (prev) prev.matched = [...new Set([...prev.matched, ...labels])];
        else merged.set(h.id, { ...h, matched: [...labels] });
      }
    });
    // Tất cả câu đều lỗi → báo lỗi của câu đầu (thường cùng nguyên nhân: key sai, hết lượt, mất mạng).
    if (failed.length === queries.size) {
      const first = runs.find((r) => r.status === 'rejected') as PromiseRejectedResult;
      throw first.reason;
    }
    // Bỏ tiệm ngoài bán kính, giữ tối đa SHOP_SEARCH_MAX_RESULTS tiệm gần nhất.
    const radiusKm = config.SHOP_SEARCH_RADIUS_KM;
    const inRange = [...merged.values()]
      .map((h) => ({ ...h, distanceKm: Math.round(distanceKm(center, h) * 100) / 100 }))
      .filter((h) => h.distanceKm <= radiusKm)
      .sort((a, b) => a.distanceKm - b.distanceKm || a.name.localeCompare(b.name, 'vi'));
    // Giờ mở cửa chuẩn hoá theo giờ VN lúc trả về (không cache: "đang mở" đổi theo phút).
    const now = new Date();
    const items = inRange.slice(0, config.SHOP_SEARCH_MAX_RESULTS).map((h) => ({ ...h, ...normalizeHours(h.openingHours, now) }));
    return {
      provider: shops.name,
      center,
      radiusKm,
      items,
      /** Số tiệm trong bán kính bị cắt vì vượt giới hạn. */
      truncated: inRange.length - items.length,
      failed,
    };
  });

  // Đại lý đã lưu (C7): bản chụp cửa hàng, mới lưu lên đầu. Không gọi Serper.
  const own = async (uid: string, id: string) => {
    const s = await store.savedShops.get(id);
    if (!s || s.contractorId !== uid) throw new AppError('NOT_FOUND', 'Không tìm thấy đại lý đã lưu');
    return s;
  };

  app.get('/v1/me/saved-shops', async (req) => {
    const u = requireUser(req, 'contractor');
    const items = await store.savedShops.listByContractor(u.uid);
    items.sort((a, b) => (b.createdAt > a.createdAt ? 1 : b.createdAt < a.createdAt ? -1 : 0));
    const now = new Date();
    return { items: items.map((s) => withHours(s, now)) };
  });

  /** Lưu (hoặc lưu lại = cập nhật bản chụp) 1 cửa hàng. Cùng placeKey → cùng 1 dòng. */
  app.post('/v1/me/saved-shops', async (req, reply) => {
    const u = requireUser(req, 'contractor');
    const body = SaveShop.parse(req.body);
    const { note, ...rest } = body;
    const saved = await store.savedShops.upsert({ ...rest, contractorId: u.uid, ...(note !== undefined ? { note } : {}) });
    reply.status(saved.updatedAt ? 200 : 201);
    return withHours(saved);
  });

  app.patch<{ Params: { id: string } }>('/v1/me/saved-shops/:id', async (req) => {
    const u = requireUser(req, 'contractor');
    await own(u.uid, req.params.id);
    const { note } = NotePatch.parse(req.body);
    return withHours(await store.savedShops.update(req.params.id, { note, updatedAt: new Date().toISOString() }));
  });

  app.delete<{ Params: { id: string } }>('/v1/me/saved-shops/:id', async (req, reply) => {
    const u = requireUser(req, 'contractor');
    await own(u.uid, req.params.id);
    await store.savedShops.remove(req.params.id);
    reply.status(204);
  });
}
