import type { FastifyInstance } from 'fastify';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import {
  ConfirmMeasurementBody,
  ManualMeasurementBody,
  PhotoMeasurementBody,
  RoomBody,
  RoomPatchBody,
} from './rooms.schema.js';
import { roomsService } from './rooms.service.js';

type P = { Params: { id: string } };
type PR = { Params: { id: string; roomId: string } };

/** 2 ảnh điện thoại dạng base64 (HEIC/JPG ~1.5–5 MB/ảnh). */
const PHOTO_BODY_LIMIT = 40 * 1024 * 1024;

export async function roomsRoutes(app: FastifyInstance, deps: Deps) {
  const svc = roomsService(deps);
  app.addHook('onClose', async () => {
    await Promise.allSettled([...svc.jobs]);
  });

  app.get<P>('/v1/projects/:id/rooms', async (req) => ({
    items: await svc.listRooms(requireUser(req, 'contractor', 'client'), req.params.id),
  }));

  app.post<P>('/v1/projects/:id/rooms', async (req, reply) => {
    reply.status(201);
    return svc.addRoom(requireUser(req, 'contractor'), req.params.id, RoomBody.parse(req.body));
  });

  app.patch<PR>('/v1/projects/:id/rooms/:roomId', async (req) =>
    svc.updateRoom(requireUser(req, 'contractor'), req.params.id, req.params.roomId, RoomPatchBody.parse(req.body)),
  );

  app.get<PR>('/v1/projects/:id/rooms/:roomId/measurements', async (req) => ({
    items: await svc.history(requireUser(req, 'contractor', 'client'), req.params.id, req.params.roomId),
  }));

  app.post<PR>('/v1/projects/:id/rooms/:roomId/measurements', async (req, reply) => {
    reply.status(201);
    return svc.addManual(
      requireUser(req, 'contractor'),
      req.params.id,
      req.params.roomId,
      ManualMeasurementBody.parse(req.body),
    );
  });

  app.post<PR>(
    '/v1/projects/:id/rooms/:roomId/measurements/photo',
    { bodyLimit: PHOTO_BODY_LIMIT },
    async (req, reply) => {
      reply.status(202);
      return svc.addPhoto(
        requireUser(req, 'contractor'),
        req.params.id,
        req.params.roomId,
        PhotoMeasurementBody.parse(req.body),
      );
    },
  );

  app.get<P>('/v1/measurements/:id', async (req) =>
    svc.get(requireUser(req, 'contractor', 'client'), req.params.id),
  );

  app.post<P>('/v1/measurements/:id/confirm', async (req) =>
    svc.confirm(requireUser(req, 'contractor'), req.params.id, ConfirmMeasurementBody.parse(req.body ?? {})),
  );
}
