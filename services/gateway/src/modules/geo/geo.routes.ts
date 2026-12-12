import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';

const Coord = z.object({ lat: z.coerce.number().min(-90).max(90), lng: z.coerce.number().min(-180).max(180) });
const Search = z.object({ q: z.string().trim().min(2).max(200), lat: z.coerce.number().optional(), lng: z.coerce.number().optional() });

/** Chọn địa chỉ dự án trên bản đồ: dò ngược toạ độ → địa chỉ, tìm địa chỉ → toạ độ (thợ). */
export async function geoRoutes(app: FastifyInstance, { geocoder }: Deps) {
  app.get('/v1/geo/reverse', async (req) => {
    requireUser(req, 'contractor');
    const { lat, lng } = Coord.parse(req.query);
    return { provider: geocoder.provider, place: await geocoder.reverse(lat, lng) };
  });

  app.get('/v1/geo/search', async (req) => {
    requireUser(req, 'contractor');
    const { q, lat, lng } = Search.parse(req.query);
    const near = lat !== undefined && lng !== undefined ? { lat, lng } : undefined;
    return { provider: geocoder.provider, items: await geocoder.search(q, near) };
  });
}
