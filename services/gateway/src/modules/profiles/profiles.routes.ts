import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { projectForUser } from '../../shared/access.js';
import { requireUser } from '../../shared/auth.js';
import { PlaceInput, toPlace } from '../../geo/place.js';
import { AppError } from '../../shared/errors.js';
import { normalizeEmail, normalizePhoneVN } from '../../shared/identity.js';
import { sha256Hex } from '../../storage/file-storage.js';
import type { ContractorProfile } from '../../store/types.js';
import { CONTRACTOR_SPECIALTIES, SPECIALTY_IDS } from './specialties.js';
import { summarize } from '../reviews/reviews.service.js';

type P = { Params: { id: string } };

const ProfileBody = z.object({
  displayName: z.string().trim().min(1).max(120),
  phone: z.string().trim().max(30).optional(),
  email: z.string().trim().max(200).optional(),
  companyName: z.string().trim().max(200).optional(),
  address: z.string().trim().max(300).optional(),
  /** Vị trí văn phòng / xưởng, chọn bằng cùng bộ chọn bản đồ với dự án. */
  officeLocation: PlaceInput.optional(),
  taxCode: z
    .string()
    .trim()
    .regex(/^\d{10}(-\d{3})?$/, 'Mã số thuế: 10 số hoặc 10 số-3 số')
    .optional(),
  /** Khu vực giá mặc định: id trong GET /v1/profile-options (regions). */
  priceRegion: z.string().trim().min(1).max(40).optional(),
  specialties: z.array(z.enum(SPECIALTY_IDS)).max(SPECIALTY_IDS.length).default([]),
});

type Region = { id: string; name: string; period: string; as_of: string; verified: boolean };

const LOGO_FORMATS = new Set(['png', 'jpg', 'jpeg', 'webp']);

/** A2: hồ sơ thợ (tên, đơn vị, liên hệ, MST, logo). In lên báo giá/hợp đồng; khách của dự án xem được. */
export async function profilesRoutes(app: FastifyInstance, { store, files, python }: Deps) {
  async function regions() {
    return ((await python.catalogRegions()) as { items: Region[] }).items.map((r) => ({
      id: r.id, name: r.name, period: r.period, asOf: r.as_of, verified: r.verified,
    }));
  }

  /** Lựa chọn cho form hồ sơ: khu vực có bảng giá (estimator) + danh mục chuyên môn. */
  app.get('/v1/profile-options', async (req) => {
    requireUser(req, 'contractor', 'client');
    return { regions: await regions(), specialties: CONTRACTOR_SPECIALTIES };
  });

  /** Hồ sơ + logo + điểm đánh giá trung bình (H4). */
  async function view(p: ContractorProfile) {
    return {
      ...p,
      ...(p.logo ? { logoUrl: files.thumbnailUrl(p.logo).url } : {}),
      rating: summarize(await store.reviews.listByContractor(p.id)),
    };
  }

  app.get('/v1/me/profile', async (req) => {
    const u = requireUser(req, 'contractor');
    const p = await store.contractors.get(u.uid);
    if (!p) throw new AppError('NOT_FOUND', 'Chưa có hồ sơ thợ');
    return view(p);
  });

  app.put('/v1/me/profile', async (req) => {
    const u = requireUser(req, 'contractor');
    const b = ProfileBody.parse(req.body);
    const phoneE164 = b.phone ? normalizePhoneVN(b.phone) : undefined;
    const emailLower = b.email ? normalizeEmail(b.email) : undefined;
    if (b.phone && !phoneE164) throw new AppError('VALIDATION_ERROR', 'SĐT không hợp lệ');
    if (b.email && !emailLower) throw new AppError('VALIDATION_ERROR', 'Email không hợp lệ');
    if (b.priceRegion && !(await regions()).some((r) => r.id === b.priceRegion)) {
      throw new AppError('VALIDATION_ERROR', `Khu vực giá '${b.priceRegion}' chưa có bảng giá`);
    }
    const cur = await store.contractors.get(u.uid);
    return view(
      await store.contractors.upsert(u.uid, {
        displayName: b.displayName,
        ...(phoneE164 ? { phoneE164 } : {}),
        ...(emailLower ? { emailLower } : {}),
        ...(b.companyName ? { companyName: b.companyName } : {}),
        ...(b.address ? { address: b.address } : {}),
        ...(b.officeLocation ? { officeLocation: toPlace(b.officeLocation) } : {}),
        ...(b.taxCode ? { taxCode: b.taxCode } : {}),
        ...(b.priceRegion ? { priceRegion: b.priceRegion } : {}),
        specialties: [...new Set(b.specialties)],
        ...(cur?.logo ? { logo: cur.logo } : {}),
      }),
    );
  });

  /** multipart: file (1 ảnh PNG/JPG/WebP ≤ 25 MB). Cần có hồ sơ trước. */
  app.post('/v1/me/profile/logo', async (req) => {
    const u = requireUser(req, 'contractor');
    const cur = await store.contractors.get(u.uid);
    if (!cur) throw new AppError('CONFLICT', 'Lưu hồ sơ trước khi tải logo');
    const part = await req.file();
    if (!part) throw new AppError('VALIDATION_ERROR', 'Chưa có file logo');
    const data = await part.toBuffer();
    if (part.file.truncated) throw new AppError('PAYLOAD_TOO_LARGE', 'Logo quá 25 MB');
    const f = await files.upload(data, { folder: `handoff/contractors/${u.uid}`, publicId: `logo-${sha256Hex(data)}` });
    if (!LOGO_FORMATS.has(f.format.toLowerCase())) {
      await files.delete(f.publicId);
      throw new AppError('VALIDATION_ERROR', `Logo phải là PNG/JPG/WebP (nhận '${f.format}')`);
    }
    if (cur.logo && cur.logo.publicId !== f.publicId) await files.delete(cur.logo.publicId);
    const { id: _id, createdAt: _c, updatedAt: _u, ...rest } = cur;
    return view(await store.contractors.upsert(u.uid, { ...rest, logo: { publicId: f.publicId, version: f.version, format: f.format } }));
  });

  /** Khách của dự án (và thợ) xem thẻ thông tin thợ. */
  app.get<P>('/v1/projects/:id/contractor', async (req) => {
    const u = requireUser(req, 'contractor', 'client');
    const p = await projectForUser(store, u, req.params.id);
    const c = await store.contractors.get(p.contractorId);
    return c ? view(c) : { id: p.contractorId, displayName: p.contractorId, missing: true, rating: summarize(await store.reviews.listByContractor(p.contractorId)) };
  });
}
