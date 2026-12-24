import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { clientProject, ownedProject, projectForUser } from '../../shared/access.js';
import type { AuthUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { resolveConfirmer, type OnBehalfInput } from '../../shared/on-behalf.js';
import { assertTransition, type Transitions } from '../../shared/state-machine.js';
import type { PhotoKind, PunchItem, PunchStatus } from '../../store/types.js';
import { paymentsService } from '../payments/payments.service.js';
import { photosService } from '../photos/photos.service.js';
import { PENDING_WARRANTY } from '../warranty/warranty.service.js';
import { moveProject } from '../projects/projects.transitions.js';

/** docs/01-requirements/state-machines.md#punch-item */
export const PUNCH_TRANSITIONS: Transitions<PunchStatus> = {
  open: ['fixed'],
  fixed: ['closed', 'open'],
};

/** Khách ghi lỗi trong lúc thi công / nghiệm thu. */
const PUNCH_OPEN_IN = ['in_progress', 'acceptance'];

/** Ảnh punch list: tải qua POST /v1/projects/{id}/photos (kind=handover) rồi gửi id. */
const PhotoId = z.string().min(1).optional();
/** Bản cũ gửi chuỗi ảnh: không nhận nữa, báo rõ thay vì bỏ qua. */
const NoLegacyPhoto = z
  .undefined({ error: 'Không gửi ảnh dạng chuỗi nữa: tải qua POST /v1/projects/{id}/photos (kind=handover) rồi gửi photoId' })
  .optional();

export const PunchBody = z.object({
  note: z.string().trim().min(1).max(2000),
  location: z.string().trim().max(120).optional(),
  photoId: PhotoId,
  photo: NoLegacyPhoto,
});
export const FixBody = z.object({ note: z.string().trim().max(2000).optional(), photoId: PhotoId, photo: NoLegacyPhoto });

/** Ảnh lỗi / ảnh đã sửa: ảnh bàn giao (cả 2 bên tải được); thợ có thể dùng ảnh tiến độ. */
const PUNCH_PHOTO_KINDS: PhotoKind[] = ['handover'];
const FIX_PHOTO_KINDS: PhotoKind[] = ['handover', 'progress'];

function addMonths(iso: string, months: number) {
  const d = new Date(iso);
  d.setUTCMonth(d.getUTCMonth() + months);
  return d.toISOString();
}

/** H1 (punch list), bàn giao → bảo hành, đóng dự án (đợt giữ bảo hành đến hạn). */
export function acceptanceService(deps: Deps) {
  const { store } = deps;
  const photos = photosService(deps);

  /** Kèm ảnh để app hiện (thu nhỏ + gốc ký 1 giờ). */
  async function view(it: PunchItem) {
    const one = async (id?: string) => (id ? ((await photos.views([id]))[0] ?? null) : null);
    return { ...it, photo: await one(it.photoId), fixPhoto: await one(it.fixPhotoId) };
  }

  async function load(id: string) {
    const it = await store.punchItems.get(id);
    if (!it) throw new AppError('NOT_FOUND', 'Không tìm thấy mục lỗi');
    return it;
  }

  return {
    async list(user: AuthUser, projectId: string) {
      const p = await projectForUser(store, user, projectId);
      return Promise.all((await store.punchItems.listByProject(p.id)).sort((a, b) => a.seq - b.seq).map(view));
    },

    async create(user: AuthUser, projectId: string, body: z.infer<typeof PunchBody>) {
      const p = await clientProject(store, user, projectId);
      if (!PUNCH_OPEN_IN.includes(p.status)) {
        throw new AppError('CONFLICT', `Dự án đang '${p.status}': lỗi sau bàn giao là bảo hành`);
      }
      const [photoId] = body.photoId ? await photos.attach(p.id, [body.photoId], PUNCH_PHOTO_KINDS) : [];
      const seq = (await store.punchItems.listByProject(p.id)).length + 1;
      return view(
        await store.punchItems.create({
          projectId: p.id, seq, status: 'open', note: body.note,
          ...(body.location ? { location: body.location } : {}),
          ...(photoId ? { photoId } : {}),
          reopenCount: 0, createdBy: user.uid,
        }),
      );
    },

    async fix(user: AuthUser, id: string, body: z.infer<typeof FixBody>) {
      const it = await load(id);
      await ownedProject(store, user, it.projectId);
      assertTransition(PUNCH_TRANSITIONS, it.status, 'fixed');
      const [fixPhotoId] = body.photoId ? await photos.attach(it.projectId, [body.photoId], FIX_PHOTO_KINDS) : [];
      return view(
        await store.punchItems.update(it.id, {
          status: 'fixed', fixNote: body.note, ...(fixPhotoId ? { fixPhotoId } : {}), fixedAt: new Date().toISOString(),
        }),
      );
    },

    async close(user: AuthUser, id: string) {
      const it = await load(id);
      await clientProject(store, user, it.projectId);
      assertTransition(PUNCH_TRANSITIONS, it.status, 'closed');
      return view(await store.punchItems.update(it.id, { status: 'closed', closedAt: new Date().toISOString() }));
    },

    async reopen(user: AuthUser, id: string) {
      const it = await load(id);
      await clientProject(store, user, it.projectId);
      assertTransition(PUNCH_TRANSITIONS, it.status, 'open');
      return view(await store.punchItems.update(it.id, { status: 'open', reopenCount: it.reopenCount + 1 }));
    },

    /** F1 [3]: nhận bàn giao trực tiếp hoặc xác nhận thay đều cần đóng hết lỗi. */
    async handover(user: AuthUser, projectId: string, input?: OnBehalfInput) {
      return store.transaction(async (s) => {
        const { project: p, onBehalf } = await resolveConfirmer(s, user, projectId, input);
        const pending = (await s.punchItems.listByProject(p.id)).filter((i) => i.status !== 'closed');
        if (pending.length) {
          throw new AppError('CONFLICT', `Còn ${pending.length} mục lỗi chưa đóng`, { items: pending.map((i) => i.seq) });
        }
        const moved = await moveProject(s, p, 'warranty');
        const q = p.contract ? await s.quotes.get(p.contract.quoteId) : undefined;
        const now = onBehalf?.confirmedAt ?? new Date().toISOString();
        const done = await s.projects.update(moved.id, {
          handedOverAt: now,
          handoverOnBehalf: onBehalf,
          warrantyUntil: addMonths(now, q?.terms.warrantyMonths ?? 12),
        });
        await paymentsService({ ...deps, store: s }).evaluate(p.id);
        return done;
      });
    },

    /** Thợ đóng dự án (hết bảo hành): đợt giữ lại bảo hành đến hạn. */
    async closeProject(user: AuthUser, projectId: string) {
      const p = await ownedProject(store, user, projectId);
      // H3: còn yêu cầu bảo hành chưa xong thì chưa đóng dự án.
      const pending = (await store.warrantyClaims.listByProject(p.id)).filter((c) => PENDING_WARRANTY.includes(c.status));
      if (pending.length) {
        throw new AppError('CONFLICT', `Còn ${pending.length} yêu cầu bảo hành chưa xong`, { items: pending.map((c) => c.seq) });
      }
      return store.transaction(async (s) => {
        const moved = await moveProject(s, p, 'closed');
        const done = await s.projects.update(moved.id, { closedAt: new Date().toISOString() });
        await paymentsService({ ...deps, store: s }).evaluate(p.id);
        return done;
      });
    },

    /** Huỷ dự án trước khi ký. */
    async cancel(user: AuthUser, projectId: string) {
      const p = await ownedProject(store, user, projectId);
      return moveProject(store, p, 'cancelled');
    },
  };
}
