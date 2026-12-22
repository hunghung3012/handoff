import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { CommitBody, MessageBody, materialImportsService } from './material-imports.service.js';

type P = { Params: { id: string } };
type FileParams = { Params: { id: string; fileId: string } };
const EmptyBody = z.strictObject({ mode: z.literal('ai').optional() });

/** Số 13: nhập vật liệu từ Excel / CSV / PDF có chữ (theo mẫu hoặc qua AI) vào "Vật liệu của tôi". */
export async function materialImportsRoutes(app: FastifyInstance, deps: Deps) {
  const svc = materialImportsService(deps, app.log);
  const limits = { fileSize: deps.config.MATERIAL_IMPORT_MAX_BYTES };
  app.addHook('onClose', () => svc.files.drain());

  app.get('/v1/me/materials/import-template.xlsx', async (req, reply) => {
    requireUser(req, 'contractor');
    const f = await svc.template();
    return reply
      .header('content-type', f.contentType)
      .header('content-disposition', 'attachment; filename="mau-nhap-vat-lieu.xlsx"')
      .send(f.data);
  });

  /** C6 [1]: không file → phiên AI rỗng. Giữ multipart một file của app cũ. */
  app.post('/v1/me/materials/imports', async (req, reply) => {
    const u = requireUser(req, 'contractor');
    reply.status(201);
    if (!req.isMultipart()) {
      EmptyBody.parse(req.body ?? {});
      return svc.createEmpty(u.uid);
    }
    let mode: string | undefined;
    let file: { name: string; data: Buffer } | undefined;
    for await (const part of req.parts({ limits: { ...limits, files: 1 } })) {
      if (part.type === 'field' && part.fieldname === 'mode') mode = String(part.value);
      else if (part.type === 'file') {
        const data = await part.toBuffer();
        if (part.file.truncated) throw new AppError('PAYLOAD_TOO_LARGE', 'File quá lớn');
        file = { name: part.filename, data };
      }
    }
    if (!file && (!mode || mode === 'ai')) return svc.createEmpty(u.uid);
    if (mode !== 'template' && mode !== 'ai') throw new AppError('VALIDATION_ERROR', "mode phải là 'template' hoặc 'ai'");
    if (!file) throw new AppError('VALIDATION_ERROR', 'Chưa có file');
    return svc.create(u.uid, mode, file.name, file.data);
  });

  /** C6 [7]: phiên nhập qua AI (status = open | done; bỏ trống = tất cả). */
  app.get<{ Querystring: { status?: string } }>('/v1/me/materials/imports', async (req) => {
    const s = req.query.status;
    if (s !== undefined && s !== 'open' && s !== 'done') throw new AppError('VALIDATION_ERROR', "status phải là 'open' hoặc 'done'");
    return svc.list(requireUser(req, 'contractor').uid, s);
  });

  app.get<P>('/v1/me/materials/imports/:id', async (req) => svc.get(requireUser(req, 'contractor').uid, req.params.id));

  /** C6 [7]: xoá phiên nhập dở (đã nhập thì không xoá). */
  app.delete<P>('/v1/me/materials/imports/:id', async (req, reply) => {
    await svc.remove(requireUser(req, 'contractor').uid, req.params.id);
    return reply.status(204).send();
  });

  /** C6 [1]: trả danh sách ngay khi các bản gốc đã được lưu. */
  app.post<P>('/v1/me/materials/imports/:id/files', async (req, reply) => {
    const { uid } = requireUser(req, 'contractor');
    if (!req.isMultipart()) throw new AppError('VALIDATION_ERROR', 'Cần multipart/form-data');
    const inputs = [];
    for await (const part of req.parts({ limits })) {
      if (part.type !== 'file') continue;
      const data = await part.toBuffer();
      if (part.file.truncated) throw new AppError('PAYLOAD_TOO_LARGE', 'File quá lớn');
      inputs.push({ name: part.filename, data });
    }
    reply.status(201);
    return svc.files.upload(uid, req.params.id, inputs);
  });

  /** C6 [1]: danh sách không kèm bảng thô. */
  app.get<P>('/v1/me/materials/imports/:id/files', async (req) =>
    svc.files.list(requireUser(req, 'contractor').uid, req.params.id),
  );

  /** C6 [1]: chi tiết kèm bảng thô của riêng file. */
  app.get<FileParams>('/v1/me/materials/imports/:id/files/:fileId', async (req) =>
    svc.files.detail(requireUser(req, 'contractor').uid, req.params.id, req.params.fileId),
  );

  /** C6 [1]: xoá file và cập nhật lại nguồn khi phiên AI còn mở. */
  app.delete<FileParams>('/v1/me/materials/imports/:id/files/:fileId', async (req, reply) => {
    await svc.files.remove(requireUser(req, 'contractor').uid, req.params.id, req.params.fileId);
    return reply.status(204).send();
  });

  /** C6 [1]: xem bảng gộp của các file đã đọc. */
  app.get<P>('/v1/me/materials/imports/:id/source', async (req) => svc.source(requireUser(req, 'contractor').uid, req.params.id));

  app.post<P>('/v1/me/materials/imports/:id/messages', async (req) => {
    const { uid } = requireUser(req, 'contractor');
    return svc.files.whenIdle(uid, req.params.id, () => svc.message(uid, req.params.id, MessageBody.parse(req.body).text));
  });

  app.post<P>('/v1/me/materials/imports/:id/commit', async (req) => {
    const { uid } = requireUser(req, 'contractor');
    return svc.files.whenIdle(uid, req.params.id, () => svc.commit(uid, req.params.id, CommitBody.parse(req.body ?? {})));
  });
}
