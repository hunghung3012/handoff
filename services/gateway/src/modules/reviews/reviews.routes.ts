import type { FastifyInstance } from 'fastify';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { ReplyBody, ReviewBody, reviewsService } from './reviews.service.js';

type P = { Params: { id: string } };

/** H4: đánh giá thợ. */
export async function reviewsRoutes(app: FastifyInstance, deps: Deps) {
  const svc = reviewsService(deps);
  app.get<P>('/v1/projects/:id/review', async (req) => ({ review: await svc.get(requireUser(req, 'contractor', 'client'), req.params.id) }));
  app.put<P>('/v1/projects/:id/review', async (req) => svc.upsert(requireUser(req, 'client'), req.params.id, ReviewBody.parse(req.body)));
  app.post<P>('/v1/projects/:id/review/reply', async (req) =>
    svc.reply(requireUser(req, 'contractor'), req.params.id, ReplyBody.parse(req.body)),
  );
}
