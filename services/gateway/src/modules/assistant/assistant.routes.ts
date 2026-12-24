import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { EditBody, InspectBody, MessageBody, ProposalBody, RetextureBody } from './assistant.schema.js';
import { assistantService } from './assistant.service.js';

type P = { Params: { id: string } };

/** C5: chat AI gợi ý vật liệu (thợ); khách xem đề xuất đã chốt. */
export async function assistantRoutes(app: FastifyInstance, deps: Deps) {
  const svc = assistantService(deps, app.log);
  app.addHook('onClose', async () => { await Promise.all([...svc.jobs]); });
  app.get<P>('/v1/projects/:id/assistant/conversations', async (req) => ({
    items: await svc.list(requireUser(req, 'contractor', 'client'), req.params.id),
  }));
  app.post<P>('/v1/projects/:id/assistant/conversations', async (req, reply) => {
    reply.status(201);
    const b = z.object({ title: z.string().trim().max(120).optional() }).parse(req.body ?? {});
    return svc.create(requireUser(req, 'contractor'), req.params.id, b.title);
  });
  app.get<P>('/v1/assistant/conversations/:id', async (req) => svc.get(requireUser(req, 'contractor', 'client'), req.params.id));
  app.post<P>('/v1/assistant/conversations/:id/messages', async (req) =>
    svc.send(requireUser(req, 'contractor'), req.params.id, MessageBody.parse(req.body ?? {})),
  );
  app.put<P>('/v1/assistant/conversations/:id/proposal', async (req) =>
    svc.setProposal(requireUser(req, 'contractor'), req.params.id, ProposalBody.parse(req.body).items),
  );
  app.post<P>('/v1/assistant/conversations/:id/image', async (req) => svc.image(requireUser(req, 'contractor'), req.params.id));
  /** C5 [4]: chỉ thợ được kiểm tra ảnh, vẽ và xác nhận chỉnh ảnh. */
  app.post<P>('/v1/assistant/conversations/:id/retexture/inspect', async (req) =>
    svc.inspect(requireUser(req, 'contractor'), req.params.id, InspectBody.parse(req.body).photoId),
  );
  for (const [path, schema] of [['retexture', RetextureBody], ['retexture/edit', EditBody]] as const) {
    app.post<P>('/v1/assistant/conversations/:id/' + path, async (req, reply) => {
      const result = await svc.retexture(requireUser(req, 'contractor'), req.params.id, schema.parse(req.body));
      return reply.status(202).send(result);
    });
  }
  app.post<P>('/v1/assistant/conversations/:id/finalize', async (req) =>
    svc.finalize(requireUser(req, 'contractor'), req.params.id),
  );
}
