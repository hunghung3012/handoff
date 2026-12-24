import type { FastifyInstance } from 'fastify';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { evidenceViews } from '../../shared/on-behalf.js';
import { ChangeOrderInput, RespondBody, changeOrdersService } from './change-orders.service.js';

type P = { Params: { id: string } };

export async function changeOrdersRoutes(app: FastifyInstance, deps: Deps) {
  const svc = changeOrdersService(deps);
  const evidence = evidenceViews(deps);

  app.post<P>('/v1/projects/:id/change-orders', async (req, reply) => {
    reply.status(201);
    return svc.create(requireUser(req, 'contractor'), req.params.id, ChangeOrderInput.parse(req.body));
  });
  app.get<P>('/v1/projects/:id/change-orders', async (req) => ({
    items: await evidence.list(await svc.list(requireUser(req, 'contractor', 'client'), req.params.id)),
  }));
  app.put<P>('/v1/change-orders/:id', async (req) =>
    svc.update(requireUser(req, 'contractor'), req.params.id, ChangeOrderInput.parse(req.body)),
  );
  /** G4 [2]: thợ xuất phát sinh nhập số tiền và tạo yêu cầu VietQR. */
  app.post<P>('/v1/change-orders/:id/export', async (req) => svc.export(requireUser(req, 'contractor'), req.params.id));
  app.post<P>('/v1/change-orders/:id/send', async (req) => svc.send(requireUser(req, 'contractor'), req.params.id));
  app.post<P>('/v1/change-orders/:id/cancel', async (req) => svc.cancel(requireUser(req, 'contractor'), req.params.id));
  /** F1 [3]: thợ chủ dự án xác nhận thay khách. */
  app.post<P>('/v1/change-orders/:id/approve', async (req) =>
    evidence.one(await svc.respond(requireUser(req, 'client', 'contractor'), req.params.id, 'approved', RespondBody.parse(req.body ?? {}))),
  );
  app.post<P>('/v1/change-orders/:id/reject', async (req) =>
    svc.respond(requireUser(req, 'client'), req.params.id, 'rejected', RespondBody.parse(req.body ?? {})),
  );
}
