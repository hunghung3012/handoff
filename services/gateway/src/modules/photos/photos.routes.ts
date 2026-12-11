import multipart from '@fastify/multipart';
import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { PHOTO_KINDS, photosService } from './photos.service.js';

type P = { Params: { id: string } };

/** Ảnh điện thoại: HEIC/JPG thường 1–8 MB. */
const MAX_FILE_BYTES = 25 * 1024 * 1024;
const MAX_FILES = 10;

const Fields = z.object({
  kind: z.enum(PHOTO_KINDS as [string, ...string[]]),
  roomId: z.string().optional(),
  takenAt: z.string().datetime().optional(),
});

export async function photosRoutes(app: FastifyInstance, deps: Deps) {
  const svc = photosService(deps);
  await app.register(multipart, { limits: { fileSize: MAX_FILE_BYTES, files: MAX_FILES } });

  /** multipart/form-data: kind, roomId?, takenAt?, file (1..10 ảnh). Trả ảnh đã lưu (trùng → bản cũ, duplicate=true). */
  app.post<P>('/v1/projects/:id/photos', async (req, reply) => {
    const user = requireUser(req, 'contractor', 'client');
    if (!req.isMultipart()) throw new AppError('VALIDATION_ERROR', 'Cần multipart/form-data');
    const fields: Record<string, string> = {};
    const buffers: Buffer[] = [];
    for await (const part of req.parts()) {
      if (part.type === 'file') {
        const buf = await part.toBuffer();
        if (part.file.truncated) throw new AppError('PAYLOAD_TOO_LARGE', 'Ảnh quá 25 MB');
        buffers.push(buf);
      } else {
        fields[part.fieldname] = String(part.value);
      }
    }
    if (!buffers.length) throw new AppError('VALIDATION_ERROR', 'Chưa có ảnh (trường file)');
    const f = Fields.parse(fields);
    const items = [];
    for (const data of buffers) {
      items.push(
        await svc.upload(user, req.params.id, {
          kind: f.kind as (typeof PHOTO_KINDS)[number],
          roomId: f.roomId,
          takenAt: f.takenAt,
          data,
        }),
      );
    }
    reply.status(201);
    return { items };
  });

  app.get<P & { Querystring: { kind?: string; roomId?: string } }>('/v1/projects/:id/photos', async (req) => ({
    items: await svc.list(requireUser(req, 'contractor', 'client'), req.params.id, req.query),
  }));

  app.get<P>('/v1/photos/:id/url', async (req) => svc.url(requireUser(req, 'contractor', 'client'), req.params.id));
}
