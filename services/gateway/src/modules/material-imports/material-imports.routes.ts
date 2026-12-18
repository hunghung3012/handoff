import type { FastifyInstance } from 'fastify';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { CommitBody, MessageBody, materialImportsService } from './material-imports.service.js';

type P = { Params: { id: string } };
const MAX_FILE = 10 * 1024 * 1024;

/** Số 13: nhập vật liệu từ Excel / CSV / PDF có chữ (theo mẫu hoặc qua AI) vào "Vật liệu của tôi". */
export async function materialImportsRoutes(app: FastifyInstance, deps: Deps) {
  const svc = materialImportsService(deps);

  app.get('/v1/me/materials/import-template.xlsx', async (req, reply) => {
    requireUser(req, 'contractor');
    const f = await svc.template();
    return reply
      .header('content-type', f.contentType)
      .header('content-disposition', 'attachment; filename="mau-nhap-vat-lieu.xlsx"')
      .send(f.data);
  });

  /** multipart: mode = template | ai, file (≤ 10 MB). Qua AI: chạy luôn lượt đầu (AI đọc file, hỏi lại). */
  app.post('/v1/me/materials/imports', async (req, reply) => {
    const u = requireUser(req, 'contractor');
    let mode: string | undefined;
    let file: { name: string; data: Buffer } | undefined;
    for await (const part of req.parts()) {
      if (part.type === 'field' && part.fieldname === 'mode') mode = String(part.value);
      else if (part.type === 'file') {
        const data = await part.toBuffer();
        if (part.file.truncated || data.length > MAX_FILE) throw new AppError('PAYLOAD_TOO_LARGE', 'File quá 10 MB');
        file = { name: part.filename, data };
      }
    }
    if (mode !== 'template' && mode !== 'ai') throw new AppError('VALIDATION_ERROR', "mode phải là 'template' hoặc 'ai'");
    if (!file) throw new AppError('VALIDATION_ERROR', 'Chưa có file');
    reply.status(201);
    return svc.create(u.uid, mode, file.name, file.data);
  });

  app.get<P>('/v1/me/materials/imports/:id', async (req) => svc.get(requireUser(req, 'contractor').uid, req.params.id));

  /** C6 [3]: xem các bảng thô đã đọc từ file gốc. */
  app.get<P>('/v1/me/materials/imports/:id/source', async (req) => svc.source(requireUser(req, 'contractor').uid, req.params.id));

  app.post<P>('/v1/me/materials/imports/:id/messages', async (req) =>
    svc.message(requireUser(req, 'contractor').uid, req.params.id, MessageBody.parse(req.body).text),
  );

  app.post<P>('/v1/me/materials/imports/:id/commit', async (req) =>
    svc.commit(requireUser(req, 'contractor').uid, req.params.id, CommitBody.parse(req.body ?? {})),
  );
}
