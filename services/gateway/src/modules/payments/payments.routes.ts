import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { paymentsService } from './payments.service.js';

type P = { Params: { id: string } };

const PayBody = z.object({
  note: z.string().trim().max(1000).optional(),
  /** Ảnh chuyển khoản đã tải qua POST /v1/projects/{id}/photos (kind=payment). */
  proofPhotoIds: z.array(z.string().min(1)).max(5).default([]),
  /** Bản cũ gửi chuỗi ảnh: không nhận nữa, báo rõ thay vì bỏ qua. */
  proofPhotos: z
    .undefined({ error: 'Không gửi ảnh dạng chuỗi nữa: tải qua POST /v1/projects/{id}/photos (kind=payment) rồi gửi proofPhotoIds' })
    .optional(),
});

const ProgressBody = z.object({
  lines: z
    .array(z.object({ index: z.number().int().min(0), percent: z.number().min(0).max(100) }))
    .min(1),
  note: z.string().trim().max(1000).optional(),
  /** Ảnh tiến độ đã tải qua POST /v1/projects/{id}/photos (kind=progress). */
  photoIds: z.array(z.string().min(1)).max(10).default([]),
  /** Bản cũ gửi chuỗi ảnh: không nhận nữa, báo rõ thay vì bỏ qua. */
  photos: z.undefined({ error: 'Không gửi ảnh dạng chuỗi nữa: tải qua POST /v1/projects/{id}/photos (kind=progress) rồi gửi photoIds' }).optional(),
});

export async function paymentsRoutes(app: FastifyInstance, deps: Deps) {
  const svc = paymentsService(deps);

  app.get<P>('/v1/projects/:id/milestones', async (req) => ({
    items: await svc.list(requireUser(req, 'contractor', 'client'), req.params.id),
  }));
  app.post<P>('/v1/milestones/:id/pay', async (req) =>
    svc.pay(requireUser(req, 'client'), req.params.id, PayBody.parse(req.body ?? {})),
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
