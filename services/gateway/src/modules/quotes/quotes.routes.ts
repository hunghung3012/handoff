import type { FastifyInstance } from 'fastify';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { evidenceViews } from '../../shared/on-behalf.js';
import { CreateQuoteBody, RespondBody, ReviseQuoteBody, SendQuoteBody, UpdateQuoteBody } from './quotes.schema.js';
import { quotesService, type OnApproved } from './quotes.service.js';

type P = { Params: { id: string } };

export async function quotesRoutes(app: FastifyInstance, opts: Deps & { onApproved?: OnApproved }) {
  const svc = quotesService(opts, opts.onApproved);
  const evidence = evidenceViews(opts);

  app.post<P>('/v1/projects/:id/quotes', async (req, reply) => {
    reply.status(201);
    return svc.create(requireUser(req, 'contractor'), req.params.id, CreateQuoteBody.parse(req.body));
  });
  app.get<P>('/v1/projects/:id/quotes', async (req) => ({
    items: await evidence.list(await svc.list(requireUser(req, 'contractor', 'client'), req.params.id)),
  }));
  app.get('/v1/quotes', async (req) => ({ items: await evidence.list(await svc.listAll(requireUser(req, 'contractor', 'client'))) }));
  app.get<P>('/v1/quotes/:id', async (req) =>
    evidence.one(await svc.get(requireUser(req, 'contractor', 'client'), req.params.id)),
  );
  app.patch<P>('/v1/quotes/:id', async (req) =>
    svc.update(requireUser(req, 'contractor'), req.params.id, UpdateQuoteBody.parse(req.body)),
  );
  app.post<P>('/v1/quotes/:id/send', async (req) =>
    svc.send(requireUser(req, 'contractor'), req.params.id, SendQuoteBody.parse(req.body ?? {})),
  );
  /** F1 [3]: thợ có thể thu hồi bản sent để sửa. */
  app.post<P>('/v1/quotes/:id/revise', async (req, reply) => {
    reply.status(201);
    return svc.revise(requireUser(req, 'contractor'), req.params.id, ReviseQuoteBody.parse(req.body ?? {}));
  });
  /** F1 [3]: thợ chủ dự án xác nhận thay khách. */
  app.post<P>('/v1/quotes/:id/approve', async (req) =>
    evidence.one(await svc.approve(requireUser(req, 'client', 'contractor'), req.params.id, RespondBody.parse(req.body ?? {}))),
  );
  app.post<P>('/v1/quotes/:id/reject', async (req) =>
    svc.reject(requireUser(req, 'client'), req.params.id, RespondBody.parse(req.body ?? {})),
  );
  app.post<P>('/v1/quotes/:id/request-revision', async (req) =>
    svc.requestRevision(requireUser(req, 'client'), req.params.id, RespondBody.parse(req.body ?? {})),
  );
  app.get<P>('/v1/quotes/:id/verify', async (req) =>
    svc.verify(requireUser(req, 'contractor', 'client'), req.params.id),
  );
}
