import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { OnBehalfInput, evidenceViews } from '../../shared/on-behalf.js';
import { paymentsService } from './payments.service.js';
import { ProgressBody } from './progress.schema.js';

type P = { Params: { id: string } };

const PayBody = z.object({
  onBehalf: OnBehalfInput.optional(),
  note: z.string().trim().max(1000).optional(),
  /** Ảnh chuyển khoản đã tải qua POST /v1/projects/{id}/photos (kind=payment). */
  proofPhotoIds: z.array(z.string().min(1)).max(5).default([]),
  /** Bản cũ gửi chuỗi ảnh: không nhận nữa, báo rõ thay vì bỏ qua. */
  proofPhotos: z
    .undefined({ error: 'Không gửi ảnh dạng chuỗi nữa: tải qua POST /v1/projects/{id}/photos (kind=payment) rồi gửi proofPhotoIds' })
    .optional(),
});

export async function paymentsRoutes(app: FastifyInstance, deps: Deps) {
  const svc = paymentsService(deps);
  const evidence = evidenceViews(deps);

  app.get<P>('/v1/projects/:id/milestones', async (req) => ({
    items: await evidence.list(await svc.list(requireUser(req, 'contractor', 'client'), req.params.id)),
  }));
  /** F1 [3]: thợ chủ dự án ghi nhận đã nhận tiền. */
  app.post<P>('/v1/milestones/:id/pay', async (req) =>
    evidence.one(await svc.pay(requireUser(req, 'client', 'contractor'), req.params.id, PayBody.parse(req.body ?? {}))),
  );
  app.post<P>('/v1/milestones/:id/confirm', async (req) =>
    svc.confirm(requireUser(req, 'contractor'), req.params.id),
  );

  app.get<P>('/v1/projects/:id/progress', async (req) =>
    svc.getProgress(requireUser(req, 'contractor', 'client'), req.params.id),
  );
  app.put<P>('/v1/projects/:id/progress', async (req) =>
    svc.updateProgress(requireUser(req, 'contractor'), req.params.id, ProgressBody.parse(req.body)),
  );
}
