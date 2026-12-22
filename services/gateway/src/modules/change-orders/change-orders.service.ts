import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { clientProject, ownedProject, projectForUser } from '../../shared/access.js';
import type { AuthUser } from '../../shared/auth.js';
import { camelize } from '../../shared/case.js';
import { AppError } from '../../shared/errors.js';
import { assertTransition, type Transitions } from '../../shared/state-machine.js';
import type { ChangeOrderStatus, Money3, PhotoKind, Project, Quote } from '../../store/types.js';
import { PriceOverrideBody } from '../estimates/estimates.schema.js';
import { Meters } from '../rooms/rooms.schema.js';
import { paymentsService } from '../payments/payments.service.js';
import { photosService } from '../photos/photos.service.js';

/** docs/01-requirements/state-machines.md#phát-sinh-change_order */
export const CHANGE_ORDER_TRANSITIONS: Transitions<ChangeOrderStatus> = {
  draft: ['sent', 'cancelled'],
  sent: ['approved', 'rejected', 'cancelled'],
};

/** Phát sinh chỉ có sau khi ký, trước khi bàn giao xong. */
const ACTIVE: Project['status'][] = ['contracted', 'in_progress', 'acceptance'];

export const ChangeOrderBody = z.object({
  reason: z.string().trim().min(1, 'Phát sinh phải có lý do').max(2000),
  lines: z
    .array(
      z.object({
        changeType: z.enum(['add', 'remove']),
        roomId: z.string().optional(),
        room: z.string().trim().max(80).optional(),
        surface: z.enum(['floor', 'wall', 'ceiling']),
        work: z.string().min(1),
        quantity: Meters,
        priceOverrides: z.record(z.string(), PriceOverrideBody).default({}),
      }),
    )
    .min(1)
    .max(50),
  /** Ảnh hiện trạng đã tải qua POST /v1/projects/{id}/photos (kind=survey | progress). */
  photoIds: z.array(z.string().min(1)).max(10).default([]),
  /** Bản cũ gửi chuỗi ảnh: không nhận nữa, báo rõ thay vì bỏ qua. */
  photos: z
    .undefined({ error: 'Không gửi ảnh dạng chuỗi nữa: tải qua POST /v1/projects/{id}/photos (kind=survey|progress) rồi gửi photoIds' })
    .optional(),
});

const CO_PHOTO_KINDS: PhotoKind[] = ['survey', 'progress'];

export const RespondBody = z.object({ note: z.string().trim().max(2000).optional() });

/** F3: thợ lập phát sinh (thêm/bớt + lý do) → estimator tính chênh → khách duyệt → cộng vào HĐ. */
export function changeOrdersService(deps: Deps) {
  const { store, python } = deps;

  async function contractOf(p: Project): Promise<Quote> {
    const q = p.contract ? await store.quotes.get(p.contract.quoteId) : undefined;
    if (!q) throw new AppError('CONFLICT', 'Dự án chưa có hợp đồng: thay đổi trước khi ký thì sửa báo giá');
    return q;
  }

  async function price(p: Project, body: z.infer<typeof ChangeOrderBody>) {
    const q = await contractOf(p);
    const e = await store.estimates.get(q.estimateId);
    const lines = body.lines.map((l) => {
      const room = l.roomId ? p.rooms.find((r) => r.id === l.roomId) : undefined;
      if (l.roomId && !room) throw new AppError('NOT_FOUND', `Không tìm thấy phòng ${l.roomId}`);
      return { ...l, room: room?.name ?? l.room ?? 'Chung' };
    });
    const toItem = (l: (typeof lines)[number]) => ({
      room: l.room,
      surface: l.surface,
      work: l.work,
      quantity: l.quantity,
      price_overrides: l.priceOverrides,
    });
    const m = e?.markup ?? { overheadPct: 10, profitPct: 8, vatPct: 10 };
    const res = camelize<{ delta: Money3; warnings: string[] }>(
      await python.quoteDelta({
        region: p.region,
        add_items: lines.filter((l) => l.changeType === 'add').map(toItem),
        remove_items: lines.filter((l) => l.changeType === 'remove').map(toItem),
        markup: { overhead_pct: m.overheadPct, profit_pct: m.profitPct, vat_pct: m.vatPct },
      }),
    );
    return { lines, delta: res.delta, deltaVnd: res.delta[q.priceTier], warnings: res.warnings };
  }

  async function load(id: string) {
    const co = await store.changeOrders.get(id);
    if (!co) throw new AppError('NOT_FOUND', 'Không tìm thấy phát sinh');
    return co;
  }

  async function active(user: AuthUser, projectId: string) {
    const p = await ownedProject(store, user, projectId);
    if (!ACTIVE.includes(p.status)) throw new AppError('CONFLICT', `Dự án đang '${p.status}', không lập phát sinh`);
    return p;
  }

  return {
    async create(user: AuthUser, projectId: string, body: z.infer<typeof ChangeOrderBody>) {
      const p = await active(user, projectId);
      const priced = await price(p, body);
      const seq = (await store.changeOrders.listByProject(p.id)).length + 1;
      return store.changeOrders.create({
        projectId: p.id,
        seq,
        status: 'draft',
        kind: 'items',
        reason: body.reason,
        photoIds: await photosService(deps).attach(p.id, body.photoIds, CO_PHOTO_KINDS),
        ...priced,
        createdBy: user.uid,
      });
    },

    async update(user: AuthUser, id: string, body: z.infer<typeof ChangeOrderBody>) {
      const co = await load(id);
      const p = await active(user, co.projectId);
      if (co.status !== 'draft') throw new AppError('INVALID_TRANSITION', `Phát sinh '${co.status}' không sửa được`);
      const photoIds = await photosService(deps).attach(p.id, body.photoIds, CO_PHOTO_KINDS);
      return store.changeOrders.update(co.id, { reason: body.reason, photoIds, ...(await price(p, body)) });
    },

    async list(user: AuthUser, projectId: string) {
      const p = await projectForUser(store, user, projectId);
      const photos = photosService(deps);
      return Promise.all(
        (await store.changeOrders.listByProject(p.id))
          .filter((c) => user.role === 'contractor' || c.status !== 'draft')
          .sort((a, b) => b.seq - a.seq)
          .map(async (c) => ({ ...c, photos: await photos.views(c.photoIds ?? []) })),
      );
    },

    async send(user: AuthUser, id: string) {
      const co = await load(id);
      await active(user, co.projectId);
      assertTransition(CHANGE_ORDER_TRANSITIONS, co.status, 'sent');
      return store.changeOrders.update(co.id, { status: 'sent', sentAt: new Date().toISOString() });
    },

    async cancel(user: AuthUser, id: string) {
      const co = await load(id);
      await ownedProject(store, user, co.projectId);
      assertTransition(CHANGE_ORDER_TRANSITIONS, co.status, 'cancelled');
      return store.changeOrders.update(co.id, { status: 'cancelled' });
    },

    async respond(user: AuthUser, id: string, to: 'approved' | 'rejected', body: z.infer<typeof RespondBody>) {
      const co = await load(id);
      const p = await clientProject(store, user, co.projectId);
      assertTransition(CHANGE_ORDER_TRANSITIONS, co.status, to);
      if (to === 'approved' && !ACTIVE.includes(p.status)) {
        throw new AppError('CONFLICT', `Dự án đang '${p.status}', không duyệt phát sinh`);
      }
      // Trạng thái + giá trị HĐ + đợt thu ghi trong 1 transaction.
      return store.transaction(async (s) => {
        const done = await s.changeOrders.update(co.id, {
          status: to,
          respondedAt: new Date().toISOString(),
          clientNote: body.note,
        });
        if (to !== 'approved') return done;
        // Giá trị HĐ = ký + Σ phát sinh đã duyệt (estimator cộng).
        const approved = (await s.changeOrders.listByProject(p.id)).filter((c) => c.status === 'approved');
        const v = await python.contractValue({
          base_vnd: p.contract!.amountVnd,
          change_orders_vnd: approved.map((c) => c.deltaVnd),
        });
        await s.projects.update(p.id, {
          contract: { ...p.contract!, changeOrdersVnd: v.change_orders_vnd, totalVnd: v.total_vnd },
        });
        // Phát sinh tăng → 1 đợt thu riêng, đến hạn ngay. Giảm → trừ vào các đợt chưa trả (đợt sau trước).
        if (co.deltaVnd < 0) {
          const deduction = await paymentsService({ ...deps, store: s }).deductChangeOrder(co);
          return s.changeOrders.update(co.id, { deduction });
        }
        if (co.deltaVnd > 0) {
          const seq = (await s.milestones.listByProject(p.id)).length + 1;
          await s.milestones.create({
            projectId: p.id,
            changeOrderId: co.id,
            seq,
            name: `Phát sinh #${co.seq}`,
            amountVnd: co.deltaVnd,
            trigger: { type: 'signing' },
            status: 'upcoming',
            proofPhotoIds: [],
          });
          await paymentsService({ ...deps, store: s }).evaluate(p.id);
        }
        return done;
      });
    },
  };
}
