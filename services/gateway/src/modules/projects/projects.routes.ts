import type { FastifyInstance } from 'fastify';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { CreateProjectBody, UpdateProjectBody } from './projects.schema.js';
import { projectsService } from './projects.service.js';

export async function projectsRoutes(app: FastifyInstance, deps: Deps) {
  const svc = projectsService(deps);

  app.post('/v1/projects', async (req, reply) => {
    const u = requireUser(req, 'contractor');
    reply.status(201);
    return svc.create(u.uid, CreateProjectBody.parse(req.body));
  });

  app.get('/v1/projects', async (req) => {
    const u = requireUser(req, 'contractor', 'client');
    return { items: await svc.list(u) };
  });

  app.patch<{ Params: { id: string } }>('/v1/projects/:id', async (req) =>
    svc.update(requireUser(req, 'contractor'), req.params.id, UpdateProjectBody.parse(req.body)),
  );

  app.get<{ Params: { id: string } }>('/v1/projects/:id', async (req) => {
    const u = requireUser(req, 'contractor', 'client');
    return svc.getForUser(u, req.params.id);
  });
}
