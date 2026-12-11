import type { FastifyInstance } from 'fastify';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { FixBody, PunchBody, acceptanceService } from './acceptance.service.js';

type P = { Params: { id: string } };
const LIMIT = { bodyLimit: 20 * 1024 * 1024 };

export async function acceptanceRoutes(app: FastifyInstance, deps: Deps) {
  const svc = acceptanceService(deps);

  app.get<P>('/v1/projects/:id/punch-items', async (req) => ({
    items: await svc.list(requireUser(req, 'contractor', 'client'), req.params.id),
  }));
  app.post<P>('/v1/projects/:id/punch-items', LIMIT, async (req, reply) => {
    reply.status(201);
    return svc.create(requireUser(req, 'client'), req.params.id, PunchBody.parse(req.body));
  });
  app.post<P>('/v1/punch-items/:id/fix', LIMIT, async (req) =>
    svc.fix(requireUser(req, 'contractor'), req.params.id, FixBody.parse(req.body ?? {})),
  );
  app.post<P>('/v1/punch-items/:id/close', async (req) => svc.close(requireUser(req, 'client'), req.params.id));
  app.post<P>('/v1/punch-items/:id/reopen', async (req) => svc.reopen(requireUser(req, 'client'), req.params.id));

  app.post<P>('/v1/projects/:id/handover', async (req) => svc.handover(requireUser(req, 'client'), req.params.id));
  app.post<P>('/v1/projects/:id/close', async (req) => svc.closeProject(requireUser(req, 'contractor'), req.params.id));
  app.post<P>('/v1/projects/:id/cancel', async (req) => svc.cancel(requireUser(req, 'contractor'), req.params.id));
}
