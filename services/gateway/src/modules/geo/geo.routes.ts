import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { createRateLimiter } from '../../shared/rate-limit.js';

const Coord = z.object({ lat: z.coerce.number().min(-90).max(90), lng: z.coerce.number().min(-180).max(180) });
const Search = z
  .object({
    q: z.string().trim().min(2).max(200),
    lat: z.coerce.number().min(-90).max(90).optional(),
    lng: z.coerce.number().min(-180).max(180).optional(),
    limit: z.coerce.number().int().min(1).max(10).default(5),
  })
  .refine((b) => (b.lat === undefined) === (b.lng === undefined), 'lat và lng đi cùng nhau');

/**
 * Module bản đồ dùng chung (ADR-0008): mọi màn hình chọn/hiện địa điểm gọi qua đây.
 * Thêm khả năng (vd. GET /v1/geo/route, /v1/geo/distance): thêm phương thức ở GeoProvider rồi thêm route ở đây.
 */
export async function geoRoutes(app: FastifyInstance, { geo, config }: Deps) {
  const limiter = createRateLimiter({ limit: config.GEO_RATE_PER_MIN, windowMs: 60_000 });

  app.get('/v1/geo/reverse', async (req) => {
    const u = requireUser(req, 'contractor', 'client');
    const at = Coord.parse(req.query);
    limiter.hit(u.uid);
    return { provider: geo.name, place: await geo.reverse(at) };
  });

  app.get('/v1/geo/search', async (req) => {
    const u = requireUser(req, 'contractor', 'client');
    const { q, lat, lng, limit } = Search.parse(req.query);
    limiter.hit(u.uid);
    const near = lat !== undefined && lng !== undefined ? { lat, lng } : undefined;
    return { provider: geo.name, items: await geo.search(q, { ...(near ? { near } : {}), limit }) };
  });
}
