import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { clientProject, ownedProject, projectForUser } from '../../shared/access.js';
import type { AuthUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { assertTransition, type Transitions } from '../../shared/state-machine.js';
import type { Project, WarrantyClaim, WarrantyStatus } from '../../store/types.js';
import { photosService } from '../photos/photos.service.js';

/** docs/01-requirements/state-machines.md#yêu-cầu-bảo-hành-warranty_claim */
export const WARRANTY_TRANSITIONS: Transitions<WarrantyStatus> = {
  open: ['accepted', 'rejected'],
  accepted: ['resolved'],
  resolved: ['closed', 'accepted'],
};

/** Yêu cầu còn việc phải làm: chặn đóng dự án. */
export const PENDING_WARRANTY: WarrantyStatus[] = ['open', 'accepted', 'resolved'];

const PhotoId = z.string().min(1).optional();

export const ClaimBody = z.object({
  note: z.string().trim().min(1).max(2000),
  location: z.string().trim().max(120).optional(),
  photoId: PhotoId,
});
export const AcceptBody = z.object({
  /** Ngày giờ hẹn đến xử lý. */
  visitAt: z.string().datetime({ offset: true }).optional(),
  note: z.string().trim().max(2000).optional(),
});
export const RejectBody = z.object({ reason: z.string().trim().min(1, 'Từ chối bảo hành phải có lý do').max(2000) });
export const ResolveBody = z.object({ note: z.string().trim().max(2000).optional(), photoId: PhotoId });

/** H3: bảo hành sau bàn giao. Chỉ trong hạn (dự án warranty, trước warrantyUntil). */
export function warrantyService(deps: Deps) {
  const { store } = deps;
  const photos = photosService(deps);

  async function view(c: WarrantyClaim) {
    const one = async (id?: string) => (id ? ((await photos.views([id]))[0] ?? null) : null);
    return { ...c, photo: await one(c.photoId), resolvePhoto: await one(c.resolvePhotoId) };
  }

  async function load(id: string) {
    const c = await store.warrantyClaims.get(id);
    if (!c) throw new AppError('NOT_FOUND', 'Không tìm thấy yêu cầu bảo hành');
    return c;
  }

  function inWarranty(p: Project) {
    if (p.status !== 'warranty') throw new AppError('CONFLICT', `Dự án đang '${p.status}', không trong thời gian bảo hành`);
    if (p.warrantyUntil && p.warrantyUntil < new Date().toISOString()) {
      throw new AppError('CONFLICT', `Hết hạn bảo hành từ ${p.warrantyUntil.slice(0, 10)}`);
    }
  }

  async function move(c: WarrantyClaim, to: WarrantyStatus, patch: Partial<WarrantyClaim>) {
    assertTransition(WARRANTY_TRANSITIONS, c.status, to);
    return view(await store.warrantyClaims.update(c.id, { ...patch, status: to }));
  }

  return {
    async list(user: AuthUser, projectId: string) {
      const p = await projectForUser(store, user, projectId);
      return Promise.all((await store.warrantyClaims.listByProject(p.id)).sort((a, b) => b.seq - a.seq).map(view));
    },

    async create(user: AuthUser, projectId: string, body: z.infer<typeof ClaimBody>) {
      const p = await clientProject(store, user, projectId);
      inWarranty(p);
      const [photoId] = body.photoId ? await photos.attach(p.id, [body.photoId], ['handover']) : [];
      const seq = (await store.warrantyClaims.listByProject(p.id)).length + 1;
      return view(
        await store.warrantyClaims.create({
          projectId: p.id, seq, status: 'open', note: body.note,
          ...(body.location ? { location: body.location } : {}),
          ...(photoId ? { photoId } : {}),
          reopenCount: 0, createdBy: user.uid,
        }),
      );
    },

    async accept(user: AuthUser, id: string, body: z.infer<typeof AcceptBody>) {
      const c = await load(id);
      await ownedProject(store, user, c.projectId);
      return move(c, 'accepted', {
        ...(body.visitAt ? { visitAt: new Date(body.visitAt).toISOString() } : {}),
        ...(body.note ? { contractorNote: body.note } : {}),
      });
    },

    async reject(user: AuthUser, id: string, body: z.infer<typeof RejectBody>) {
      const c = await load(id);
      await ownedProject(store, user, c.projectId);
      return move(c, 'rejected', { rejectReason: body.reason });
    },

    async resolve(user: AuthUser, id: string, body: z.infer<typeof ResolveBody>) {
      const c = await load(id);
      await ownedProject(store, user, c.projectId);
      const [resolvePhotoId] = body.photoId ? await photos.attach(c.projectId, [body.photoId], ['handover', 'progress']) : [];
      return move(c, 'resolved', {
        ...(body.note ? { resolveNote: body.note } : {}),
        ...(resolvePhotoId ? { resolvePhotoId } : {}),
        resolvedAt: new Date().toISOString(),
      });
    },

    async close(user: AuthUser, id: string) {
      const c = await load(id);
      await clientProject(store, user, c.projectId);
      return move(c, 'closed', { closedAt: new Date().toISOString() });
    },

    /** Khách: thợ báo đã xử lý nhưng chưa đạt → thợ làm lại. */
    async reopen(user: AuthUser, id: string) {
      const c = await load(id);
      await clientProject(store, user, c.projectId);
      return move(c, 'accepted', { reopenCount: c.reopenCount + 1 });
    },
  };
}
