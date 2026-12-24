import type { FastifyInstance } from 'fastify';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { AddTask, CreateSchedule, PatchTask, PreviewBody } from './schedule.schema.js';
import { scheduleService } from './schedule.service.js';

type P = { Params: { id: string } };

/** F1 [6]: chỉ thợ chủ xem nháp và sửa lịch, khách đã liên kết đọc lịch đã lưu. */
export async function scheduleRoutes(app: FastifyInstance, deps: Deps) {
  const svc = scheduleService(deps);
  app.post<P>('/v1/quotes/:id/schedule-preview', async (req) =>
    svc.preview(requireUser(req, 'contractor'), req.params.id, PreviewBody.parse(req.body)));
  app.get<P>('/v1/projects/:id/schedule', async (req) =>
    svc.get(requireUser(req, 'contractor', 'client'), req.params.id));
  app.post<P>('/v1/projects/:id/schedule', async (req, reply) => {
    reply.status(201);
    return svc.create(requireUser(req, 'contractor'), req.params.id, CreateSchedule.parse(req.body));
  });
  app.post<P>('/v1/projects/:id/schedule/tasks', async (req, reply) => {
    reply.status(201);
    return svc.add(requireUser(req, 'contractor'), req.params.id, AddTask.parse(req.body));
  });
  app.patch<P>('/v1/schedule-tasks/:id', async (req) =>
    svc.patch(requireUser(req, 'contractor'), req.params.id, PatchTask.parse(req.body)));
  app.delete<P>('/v1/schedule-tasks/:id', async (req) =>
    svc.remove(requireUser(req, 'contractor'), req.params.id));
}
