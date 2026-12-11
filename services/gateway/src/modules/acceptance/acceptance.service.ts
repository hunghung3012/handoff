import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { clientProject, ownedProject, projectForUser } from '../../shared/access.js';
import type { AuthUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { assertTransition, type Transitions } from '../../shared/state-machine.js';
import type { PunchStatus } from '../../store/types.js';
import { paymentsService } from '../payments/payments.service.js';
import { moveProject } from '../projects/projects.transitions.js';

/** docs/01-requirements/state-machines.md#punch-item */
export const PUNCH_TRANSITIONS: Transitions<PunchStatus> = {
  open: ['fixed'],
  fixed: ['closed', 'open'],
};

/** Khách ghi lỗi trong lúc thi công / nghiệm thu. */
const PUNCH_OPEN_IN = ['in_progress', 'acceptance'];

const Photo = z.string().max(8_000_000);

export const PunchBody = z.object({
  note: z.string().trim().min(1).max(2000),
  location: z.string().trim().max(120).optional(),
  photo: Photo.optional(),
});
export const FixBody = z.object({ note: z.string().trim().max(2000).optional(), photo: Photo.optional() });

function addMonths(iso: string, months: number) {
  const d = new Date(iso);
  d.setUTCMonth(d.getUTCMonth() + months);
  return d.toISOString();
}

/** H1 (punch list), bàn giao → bảo hành, đóng dự án (đợt giữ bảo hành đến hạn). */
export function acceptanceService(deps: Deps) {
  const { store } = deps;

  async function load(id: string) {
    const it = await store.punchItems.get(id);
    if (!it) throw new AppError('NOT_FOUND', 'Không tìm thấy mục lỗi');
    return it;
  }

  return {
    async list(user: AuthUser, projectId: string) {
      const p = await projectForUser(store, user, projectId);
      return (await store.punchItems.listByProject(p.id)).sort((a, b) => a.seq - b.seq);
    },

    async create(user: AuthUser, projectId: string, body: z.infer<typeof PunchBody>) {
      const p = await clientProject(store, user, projectId);
      if (!PUNCH_OPEN_IN.includes(p.status)) {
        throw new AppError('CONFLICT', `Dự án đang '${p.status}': lỗi sau bàn giao là bảo hành`);
      }
      const seq = (await store.punchItems.listByProject(p.id)).length + 1;
      return store.punchItems.create({
        projectId: p.id, seq, status: 'open', ...body, reopenCount: 0, createdBy: user.uid,
      });
    },

    async fix(user: AuthUser, id: string, body: z.infer<typeof FixBody>) {
      const it = await load(id);
      await ownedProject(store, user, it.projectId);
      assertTransition(PUNCH_TRANSITIONS, it.status, 'fixed');
      return store.punchItems.update(it.id, {
        status: 'fixed', fixNote: body.note, fixPhoto: body.photo, fixedAt: new Date().toISOString(),
      });
    },

    async close(user: AuthUser, id: string) {
      const it = await load(id);
      await clientProject(store, user, it.projectId);
      assertTransition(PUNCH_TRANSITIONS, it.status, 'closed');
      return store.punchItems.update(it.id, { status: 'closed', closedAt: new Date().toISOString() });
    },

    async reopen(user: AuthUser, id: string) {
      const it = await load(id);
      await clientProject(store, user, it.projectId);
      assertTransition(PUNCH_TRANSITIONS, it.status, 'open');
      return store.punchItems.update(it.id, { status: 'open', reopenCount: it.reopenCount + 1 });
    },

    /** Khách nhận bàn giao: dự án acceptance, mọi lỗi đã đóng → warranty (tính hạn bảo hành). */
    async handover(user: AuthUser, projectId: string) {
      const p = await clientProject(store, user, projectId);
      const pending = (await store.punchItems.listByProject(p.id)).filter((i) => i.status !== 'closed');
      if (pending.length) {
        throw new AppError('CONFLICT', `Còn ${pending.length} mục lỗi chưa đóng`, { items: pending.map((i) => i.seq) });
      }
      return store.transaction(async (s) => {
        const moved = await moveProject(s, p, 'warranty');
        const q = p.contract ? await s.quotes.get(p.contract.quoteId) : undefined;
        const now = new Date().toISOString();
        const done = await s.projects.update(moved.id, {
          handedOverAt: now,
          warrantyUntil: addMonths(now, q?.terms.warrantyMonths ?? 12),
        });
        await paymentsService({ ...deps, store: s }).evaluate(p.id);
        return done;
      });
    },

    /** Thợ đóng dự án (hết bảo hành): đợt giữ lại bảo hành đến hạn. */
    async closeProject(user: AuthUser, projectId: string) {
      const p = await ownedProject(store, user, projectId);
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
