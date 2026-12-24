import type { FastifyInstance } from 'fastify';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { evidenceViews } from '../../shared/on-behalf.js';
import { CreateProjectBody, UpdateProjectBody } from './projects.schema.js';
import { projectsService } from './projects.service.js';
import { scheduleRoutes } from '../schedule/schedule.routes.js';

export async function projectsRoutes(app: FastifyInstance, deps: Deps) {
  await app.register(scheduleRoutes, deps);
  const svc = projectsService(deps);
  const evidence = evidenceViews(deps);

  app.post('/v1/projects', async (req, reply) => {
    const u = requireUser(req, 'contractor');
    reply.status(201);
    return svc.create(u.uid, CreateProjectBody.parse(req.body));
  });

  app.get('/v1/projects', async (req) => {
    const u = requireUser(req, 'contractor', 'client');
    return { items: await evidence.list(await svc.list(u)) };
  });

  app.patch<{ Params: { id: string } }>('/v1/projects/:id', async (req) =>
    svc.update(requireUser(req, 'contractor'), req.params.id, UpdateProjectBody.parse(req.body)),
  );

  app.get<{ Params: { id: string } }>('/v1/projects/:id', async (req) => {
    const u = requireUser(req, 'contractor', 'client');
    return evidence.one(await svc.getForUser(u, req.params.id));
  });
}
