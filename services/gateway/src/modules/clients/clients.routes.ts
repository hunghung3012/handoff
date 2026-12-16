import type { FastifyInstance } from 'fastify';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { ClientProfileBody, CreateClientBody, UpdateClientBody } from './clients.schema.js';
import { clientsService } from './clients.service.js';

type P = { Params: { id: string } };

export async function clientsRoutes(app: FastifyInstance, deps: Deps) {
  const svc = clientsService(deps);

  app.post('/v1/clients', async (req, reply) => {
    const u = requireUser(req, 'contractor');
    reply.status(201);
    return svc.create(u.uid, CreateClientBody.parse(req.body));
  });

  app.get('/v1/clients', async (req) => {
    const u = requireUser(req, 'contractor');
    return { items: await svc.list(u.uid) };
  });

  app.get<P>('/v1/clients/:id', async (req) => svc.get(requireUser(req, 'contractor').uid, req.params.id));

  app.patch<P>('/v1/clients/:id', async (req) =>
    svc.update(requireUser(req, 'contractor').uid, req.params.id, UpdateClientBody.parse(req.body)),
  );

  app.delete<P>('/v1/clients/:id', async (req, reply) => {
    await svc.remove(requireUser(req, 'contractor').uid, req.params.id);
    reply.status(204);
  });

  /** Hồ sơ của chính khách: tên thật, địa chỉ (thợ thấy kèm trong danh bạ). */
  app.get('/v1/me/client-profile', async (req) => svc.myProfile(requireUser(req, 'client')));
  app.put('/v1/me/client-profile', async (req) =>
    svc.updateMyProfile(requireUser(req, 'client'), ClientProfileBody.parse(req.body)),
  );
}
