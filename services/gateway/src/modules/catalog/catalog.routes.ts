import type { FastifyInstance } from 'fastify';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { ContractorMaterialCreate, ContractorMaterialPatch, MaterialQuery } from './catalog.schema.js';
import { catalogService } from './catalog.service.js';

type P = { Params: { id: string } };

/** C1: danh mục vật liệu (công bố giá + vật liệu thợ tự nhập). Thợ dùng khi lập dự toán. */
export async function catalogRoutes(app: FastifyInstance, deps: Deps) {
  const svc = catalogService(deps);

  app.get('/v1/catalog/categories', async (req) => {
    requireUser(req, 'contractor');
    const { region } = MaterialQuery.pick({ region: true }).parse(req.query);
    return svc.categories(region);
  });

  app.get('/v1/catalog/materials', async (req) => svc.search(requireUser(req, 'contractor').uid, MaterialQuery.parse(req.query)));

  app.get<P>('/v1/catalog/materials/:id', async (req) => {
    requireUser(req, 'contractor');
    const { region } = MaterialQuery.pick({ region: true }).parse(req.query);
    return svc.detail(req.params.id, region);
  });

  app.get('/v1/me/materials', async (req) => ({ items: await svc.listMine(requireUser(req, 'contractor').uid) }));

  app.post('/v1/me/materials', async (req, reply) => {
    const u = requireUser(req, 'contractor');
    reply.status(201);
    return svc.create(u.uid, ContractorMaterialCreate.parse(req.body));
  });

  /** C6 [2]: chi tiết vật liệu của thợ + lịch sử giá + dự toán đang dùng. */
  app.get<P>('/v1/me/materials/:id', async (req) => svc.mineDetail(requireUser(req, 'contractor').uid, req.params.id));

  app.patch<P>('/v1/me/materials/:id', async (req) =>
    svc.update(requireUser(req, 'contractor').uid, req.params.id, ContractorMaterialPatch.parse(req.body)),
  );

  app.delete<P>('/v1/me/materials/:id', async (req, reply) => {
    await svc.remove(requireUser(req, 'contractor').uid, req.params.id);
    reply.status(204);
  });

  /** multipart: file (1 ảnh ≤ 25 MB). */
  app.post<P>('/v1/me/materials/:id/photo', async (req) => {
    const u = requireUser(req, 'contractor');
    const part = await req.file();
    if (!part) throw new AppError('VALIDATION_ERROR', 'Chưa có file ảnh');
    const data = await part.toBuffer();
    if (part.file.truncated) throw new AppError('PAYLOAD_TOO_LARGE', 'Ảnh quá 25 MB');
    return svc.setPhoto(u.uid, req.params.id, data);
  });
}
