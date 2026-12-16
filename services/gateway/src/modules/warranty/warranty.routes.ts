import type { FastifyInstance } from 'fastify';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { AcceptBody, ClaimBody, RejectBody, ResolveBody, warrantyService } from './warranty.service.js';

type P = { Params: { id: string } };

/** H3: yêu cầu bảo hành. */
export async function warrantyRoutes(app: FastifyInstance, deps: Deps) {
  const svc = warrantyService(deps);
  app.get<P>('/v1/projects/:id/warranty-claims', async (req) => ({
    items: await svc.list(requireUser(req, 'contractor', 'client'), req.params.id),
  }));
  app.post<P>('/v1/projects/:id/warranty-claims', async (req, reply) => {
    reply.status(201);
    return svc.create(requireUser(req, 'client'), req.params.id, ClaimBody.parse(req.body));
  });
  app.post<P>('/v1/warranty-claims/:id/accept', async (req) =>
    svc.accept(requireUser(req, 'contractor'), req.params.id, AcceptBody.parse(req.body ?? {})),
  );
  app.post<P>('/v1/warranty-claims/:id/reject', async (req) =>
    svc.reject(requireUser(req, 'contractor'), req.params.id, RejectBody.parse(req.body ?? {})),
  );
  app.post<P>('/v1/warranty-claims/:id/resolve', async (req) =>
    svc.resolve(requireUser(req, 'contractor'), req.params.id, ResolveBody.parse(req.body ?? {})),
  );
  app.post<P>('/v1/warranty-claims/:id/close', async (req) => svc.close(requireUser(req, 'client'), req.params.id));
  app.post<P>('/v1/warranty-claims/:id/reopen', async (req) => svc.reopen(requireUser(req, 'client'), req.params.id));
}
