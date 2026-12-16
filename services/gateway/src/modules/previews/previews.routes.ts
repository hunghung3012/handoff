import type { FastifyInstance } from 'fastify';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { PreviewBody } from './previews.schema.js';
import { previewsService } from './previews.service.js';

type P = { Params: { id: string } };

/** C3: xem trước vật liệu (retexture). */
export async function previewsRoutes(app: FastifyInstance, deps: Deps) {
  const svc = previewsService(deps);
  app.addHook('onClose', async () => {
    await Promise.allSettled([...svc.jobs]);
  });

  app.get('/v1/retexture/textures', async (req) => {
    requireUser(req, 'contractor', 'client');
    return { items: await svc.textures() };
  });

  /** Ảnh mẫu bề mặt: public (ảnh tổng hợp dùng chung, không thuộc dự án) để app hiện bằng Image.network. */
  app.get<P>('/v1/retexture/textures/:id/image', async (req, reply) => {
    const img = await svc.textureImage(req.params.id);
    reply.header('content-type', img.contentType).header('cache-control', 'public, max-age=86400');
    return reply.send(img.data);
  });

  app.post<P>('/v1/projects/:id/previews', async (req, reply) => {
    reply.status(202);
    return svc.create(requireUser(req, 'contractor', 'client'), req.params.id, PreviewBody.parse(req.body));
  });

  app.get<P & { Querystring: { roomId?: string } }>('/v1/projects/:id/previews', async (req) => ({
    items: await svc.list(requireUser(req, 'contractor', 'client'), req.params.id, req.query),
  }));

  app.get<P>('/v1/previews/:id', async (req) => svc.get(requireUser(req, 'contractor', 'client'), req.params.id));
}
