import type { FastifyInstance } from 'fastify';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { AddPhotosBody, FindingBody } from './room-conditions.schema.js';
import { roomConditionsService } from './room-conditions.service.js';

type P = { Params: { id: string } };
type PR = { Params: { id: string; roomId: string } };

/** B6: tình trạng khu vực từ ảnh tường (docs/01-requirements/features/b6-room-condition.md). Chỉ thợ chủ dự án. */
export async function roomConditionsRoutes(app: FastifyInstance, deps: Deps) {
  const svc = roomConditionsService(deps);
  app.addHook('onClose', async () => {
    await Promise.allSettled([...svc.jobs]);
  });

  app.get<P>('/v1/projects/:id/room-conditions', async (req) => ({
    items: await svc.list(requireUser(req, 'contractor'), req.params.id),
  }));
  app.get<PR>('/v1/projects/:id/rooms/:roomId/condition', async (req) =>
    svc.get(requireUser(req, 'contractor'), req.params.id, req.params.roomId),
  );
  app.post<PR>('/v1/projects/:id/rooms/:roomId/condition/photos', async (req, reply) => {
    reply.status(202);
    return svc.addPhotos(requireUser(req, 'contractor'), req.params.id, req.params.roomId, AddPhotosBody.parse(req.body));
  });
  app.patch<PR>('/v1/projects/:id/rooms/:roomId/condition/findings', async (req) =>
    svc.setFinding(requireUser(req, 'contractor'), req.params.id, req.params.roomId, FindingBody.parse(req.body)),
  );
  app.post<PR>('/v1/projects/:id/rooms/:roomId/condition/confirm', async (req) =>
    svc.confirm(requireUser(req, 'contractor'), req.params.id, req.params.roomId),
  );
  app.post<P>('/v1/room-condition-photos/:id/retry', async (req, reply) => {
    reply.status(202);
    return svc.retry(requireUser(req, 'contractor'), req.params.id);
  });
  app.post<P>('/v1/room-condition-photos/:id/remove', async (req) => svc.remove(requireUser(req, 'contractor'), req.params.id));
}
