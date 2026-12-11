import type { FastifyInstance } from 'fastify';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { ChangeOrderBody, RespondBody, changeOrdersService } from './change-orders.service.js';

type P = { Params: { id: string } };
const LIMIT = { bodyLimit: 40 * 1024 * 1024 };

export async function changeOrdersRoutes(app: FastifyInstance, deps: Deps) {
  const svc = changeOrdersService(deps);

  app.post<P>('/v1/projects/:id/change-orders', LIMIT, async (req, reply) => {
    reply.status(201);
    return svc.create(requireUser(req, 'contractor'), req.params.id, ChangeOrderBody.parse(req.body));
  });
  app.get<P>('/v1/projects/:id/change-orders', async (req) => ({
    items: await svc.list(requireUser(req, 'contractor', 'client'), req.params.id),
  }));
  app.put<P>('/v1/change-orders/:id', LIMIT, async (req) =>
    svc.update(requireUser(req, 'contractor'), req.params.id, ChangeOrderBody.parse(req.body)),
  );
  app.post<P>('/v1/change-orders/:id/send', async (req) => svc.send(requireUser(req, 'contractor'), req.params.id));
  app.post<P>('/v1/change-orders/:id/cancel', async (req) => svc.cancel(requireUser(req, 'contractor'), req.params.id));
  app.post<P>('/v1/change-orders/:id/approve', async (req) =>
    svc.respond(requireUser(req, 'client'), req.params.id, 'approved', RespondBody.parse(req.body ?? {})),
  );
  app.post<P>('/v1/change-orders/:id/reject', async (req) =>
    svc.respond(requireUser(req, 'client'), req.params.id, 'rejected', RespondBody.parse(req.body ?? {})),
  );
}
