import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { camelize } from '../../shared/case.js';
import { isAdmin, requireAdmin, requireUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';

const MAX_PDF = 30 * 1024 * 1024;

const Fields = z.object({
  region: z.string().regex(/^[a-z0-9-]{2,40}$/, 'Khu vực dạng ha-noi'),
  period: z.string().regex(/^\d{4}Q[1-4]$/, 'Kỳ dạng 2026Q4'),
  asOf: z.string().date(),
  issuer: z.string().trim().min(1).max(200),
  docNo: z.string().trim().max(100).optional(),
  issuedOn: z.string().date().optional(),
  /** JSON mảng tên từng file (theo thứ tự file). Thiếu → tên file. */
  titles: z.string().optional(),
  apply: z.enum(['true', 'false']).default('false'),
});

/** J1: quản trị nạp công bố giá Sở XD (PDF) → estimator. Xem trước rồi mới ghi (người xác nhận, luật 5). */
export async function adminRoutes(app: FastifyInstance, { config, python }: Deps) {
  app.get('/v1/admin/me', async (req) => ({ admin: isAdmin(requireUser(req), config) }));

  app.get('/v1/admin/price-tables', async (req) => {
    requireAdmin(req, config);
    return camelize(await python.adminPriceTables());
  });

  /** multipart: region, period, asOf, issuer, docNo?, issuedOn?, titles?, apply, file (1..10 PDF ≤ 30 MB). */
  app.post('/v1/admin/price-imports', { bodyLimit: 320 * 1024 * 1024 }, async (req) => {
    requireAdmin(req, config);
    if (!req.isMultipart()) throw new AppError('VALIDATION_ERROR', 'Cần multipart/form-data');
    const raw: Record<string, string> = {};
    const files: { name: string; data: Buffer }[] = [];
    for await (const part of req.parts({ limits: { fileSize: MAX_PDF, files: 10 } })) {
      if (part.type === 'file') {
        const data = await part.toBuffer();
        if (part.file.truncated) throw new AppError('PAYLOAD_TOO_LARGE', `${part.filename}: quá 30 MB`);
        files.push({ name: part.filename, data });
      } else {
        raw[part.fieldname] = String(part.value);
      }
    }
    if (!files.length) throw new AppError('VALIDATION_ERROR', 'Chưa có file PDF (trường file)');
    const f = Fields.parse(raw);
    const titles = f.titles ? z.array(z.string().trim().min(1).max(300)).parse(JSON.parse(f.titles)) : [];
    const res = await python.adminPriceImport({
      region: f.region,
      period: f.period,
      as_of: f.asOf,
      issuer: f.issuer,
      doc_no: f.docNo ?? null,
      issued_on: f.issuedOn ?? null,
      apply: f.apply === 'true',
      documents: files.map((x, i) => ({
        title: titles[i] ?? x.name.replace(/\.pdf$/i, ''),
        pdf_b64: x.data.toString('base64'),
      })),
    });
    return camelize(res);
  });
}
