import type { FastifyInstance } from 'fastify';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { invitesService } from './invites.service.js';

type IdParams = { Params: { id: string } };

export async function invitesRoutes(app: FastifyInstance, deps: Deps) {
  const svc = invitesService(deps);

  app.get('/v1/invites/mine', async (req) => {
    const u = requireUser(req, 'client');
    return { items: await svc.listMine(u) };
  });
  app.post<IdParams>('/v1/invites/:id/accept', async (req) =>
    svc.accept(requireUser(req, 'client'), req.params.id),
  );
  app.post<IdParams>('/v1/invites/:id/decline', async (req) =>
    svc.decline(requireUser(req, 'client'), req.params.id),
  );
  app.post<IdParams>('/v1/invites/:id/revoke', async (req) =>
    svc.revoke(requireUser(req, 'contractor'), req.params.id),
  );
  app.post<IdParams>('/v1/invites/:id/reinvite', async (req) =>
    svc.reinvite(requireUser(req, 'contractor'), req.params.id),
  );
  app.get<IdParams>('/v1/projects/:id/invites', async (req) => ({
    items: await svc.listForProject(requireUser(req, 'contractor'), req.params.id),
  }));
}
