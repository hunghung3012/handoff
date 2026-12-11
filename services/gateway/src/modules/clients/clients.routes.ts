import type { FastifyInstance } from 'fastify';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { CreateClientBody } from './clients.schema.js';
import { clientsService } from './clients.service.js';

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

  app.get<{ Params: { id: string } }>('/v1/clients/:id', async (req) => {
    const u = requireUser(req, 'contractor');
    return svc.get(u.uid, req.params.id);
  });
}
