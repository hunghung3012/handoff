import type { FastifyInstance } from 'fastify';
import type { Deps } from '../../deps.js';
import { devLoginAllowed, requireUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { DEV_PAGE_HTML } from './dev-page.js';
import { AssessFields, MAX_PHOTO_BYTES, wallConditionService } from './wall-condition.service.js';

/**
 * B6: gợi ý tình trạng tường từ ảnh (model ViT ở vision, docs/03-services/wall-condition-model.md).
 * Bản thử nghiệm độc lập: chưa gắn dự án / ảnh B2, chưa lưu, chưa có màn Flutter. Trang test: GET /dev/wall-condition.
 */
export async function wallConditionRoutes(app: FastifyInstance, deps: Deps) {
  const svc = wallConditionService(deps);

  /** multipart/form-data: file (1 ảnh), grid? (1..4, mặc định 3). */
  app.post('/v1/wall-condition/assess', async (req) => {
    const user = requireUser(req, 'contractor');
    if (!req.isMultipart()) throw new AppError('VALIDATION_ERROR', 'Cần multipart/form-data');
    const fields: Record<string, string> = {};
    let photo: Buffer | undefined;
    for await (const part of req.parts({ limits: { fileSize: MAX_PHOTO_BYTES, files: 1 } })) {
      if (part.type === 'file') {
        const buf = await part.toBuffer();
        if (part.file.truncated) throw new AppError('PAYLOAD_TOO_LARGE', 'Ảnh quá 15 MB');
        photo = buf;
      } else {
        fields[part.fieldname] = String(part.value);
      }
    }
    if (!photo?.length) throw new AppError('VALIDATION_ERROR', 'Chưa có ảnh (trường file)');
    return svc.assess(user, photo, AssessFields.parse(fields).grid);
  });

  if (!devLoginAllowed(deps.config)) return;
  // Chỉ dev/test (AUTH_MODE=dev hoặc ALLOW_DEV_LOGIN=true): trang web thử model.
  app.get('/dev/wall-condition', async (_req, reply) => reply.type('text/html; charset=utf-8').send(DEV_PAGE_HTML));
}
