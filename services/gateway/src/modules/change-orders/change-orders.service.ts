import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { ownedProject, projectForUser } from '../../shared/access.js';
import { OnBehalfInput, resolveConfirmer } from '../../shared/on-behalf.js';
import type { AuthUser } from '../../shared/auth.js';
import { camelize } from '../../shared/case.js';
import { AppError } from '../../shared/errors.js';
import { assertTransition, type Transitions } from '../../shared/state-machine.js';
import type { Store } from '../../store/store.js';
import type { ChangeOrder, ChangeOrderStatus, Milestone, Money3, PhotoKind, Project, Quote } from '../../store/types.js';
import { bankTransfersService } from '../bank-transfers/bank-transfers.service.js';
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
  kind: z.literal('items').optional(),
  reason: z.string().trim().min(1, 'Phát sinh phải có lý do').max(2000),
  lines: z
    .array(
      z.object({
        changeType: z.enum(['add', 'remove']),
        roomId: z.string().optional(),
        room: z.string().trim().max(80).optional(),
        surface: z.enum(['floor', 'wall', 'ceiling', 'other']),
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

/** G4 [2]: tổng tiền do thợ nhập, đã gồm VAT nếu có. */
export const ManualChangeOrderBody = ChangeOrderBody.pick({ photoIds: true, photos: true }).extend({
  kind: z.literal('manual'),
  title: z.string().trim().max(200).optional(),
  reason: z.string({ error: 'Phát sinh phải có nội dung' }).trim().min(1, 'Phát sinh phải có nội dung').max(2000),
  amountVnd: z.number().int().positive().max(10_000_000_000),
});

export const ChangeOrderInput = z.discriminatedUnion('kind', [ChangeOrderBody, ManualChangeOrderBody]);
type ChangeOrderInput = z.infer<typeof ChangeOrderInput>;

const CO_PHOTO_KINDS: PhotoKind[] = ['survey', 'progress'];

export const RespondBody = z.object({ note: z.string().trim().max(2000).optional(), onBehalf: OnBehalfInput.optional() });

/** F3, G4 [2]: khách duyệt phát sinh theo hạng mục, thợ xuất phát sinh nhập số tiền. */
export function changeOrdersService(deps: Deps) {
  const { store, python } = deps;
  const transfers = bankTransfersService(deps);
  const photos = photosService(deps);

  async function contractOf(p: Project): Promise<Quote> {
    const q = p.contract ? await store.quotes.get(p.contract.quoteId) : undefined;
    if (!q) throw new AppError('CONFLICT', 'Dự án chưa có hợp đồng: thay đổi trước khi ký thì sửa báo giá');
    return q;
  }

  /** G4 [2]: chỉ tính chênh lệch qua estimator khi có hạng mục. */
  async function price(p: Project, body: ChangeOrderInput) {
    if (body.kind === 'manual') {
      const amount = body.amountVnd;
      return {
        title: body.title || undefined,
        lines: [],
        delta: { min: amount, median: amount, max: amount },
        deltaVnd: amount,
        warnings: [],
      };
    }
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

  async function load(id: string, s: Store = store) {
    const co = await s.changeOrders.get(id);
    if (!co) throw new AppError('NOT_FOUND', 'Không tìm thấy phát sinh');
    return co;
  }

  async function active(user: AuthUser, projectId: string, s: Store = store) {
    const p = await ownedProject(s, user, projectId);
    if (!ACTIVE.includes(p.status)) throw new AppError('CONFLICT', `Dự án đang '${p.status}', không lập phát sinh`);
    return p;
  }

  /** G4 [2]: cả hai cách duyệt đều cập nhật hợp đồng và đợt thu trong cùng transaction. */
  async function applyApproved(s: Store, p: Project, co: ChangeOrder): Promise<{ order: ChangeOrder; milestone?: Milestone }> {
    const approved = (await s.changeOrders.listByProject(p.id)).filter((c) => c.status === 'approved');
    const v = await python.contractValue({
      base_vnd: p.contract!.amountVnd,
      change_orders_vnd: approved.map((c) => c.deltaVnd),
    });
    await s.projects.update(p.id, {
      contract: { ...p.contract!, changeOrdersVnd: v.change_orders_vnd, totalVnd: v.total_vnd },
    });
    const payments = paymentsService({ ...deps, store: s });
    if (co.deltaVnd < 0) {
      const deduction = await payments.deductChangeOrder(co);
      return { order: await s.changeOrders.update(co.id, { deduction }) };
    }
    if (co.deltaVnd === 0) return { order: co };
    const seq = (await s.milestones.listByProject(p.id)).length + 1;
    const milestone = await s.milestones.create({
      projectId: p.id,
      changeOrderId: co.id,
      seq,
      name: `Phát sinh #${co.seq}`,
      amountVnd: co.deltaVnd,
      trigger: { type: 'signing' },
      status: 'upcoming',
      proofPhotoIds: [],
    });
    await payments.evaluate(p.id);
    return { order: co, milestone };
  }

  /** G4 [2], [1]: chỉ trả giao dịch đã khớp, kèm ghi chú, ảnh và địa điểm cho tiền mặt. */
  async function paymentFor(projectId: string, requestId: string) {
    const r = await store.transferRequests.get(requestId);
    if (!r || r.projectId !== projectId) throw new AppError('NOT_FOUND', 'Không tìm thấy yêu cầu chuyển khoản của dự án');
    const matched = (await store.bankTransactions.listByRequest(r.id))
      .filter((t) => t.match === 'matched')
      .sort((a, b) => a.transactionAt.localeCompare(b.transactionAt));
    const transactions = await Promise.all(
      matched.map(async ({ transactionAt, gateway, referenceCode, providerTxId, content, amountVnd, provider, proof }) => ({
        transactionAt, gateway, referenceCode, providerTxId, content, amountVnd,
        ...(provider === 'cash'
          ? { method: 'cash' as const, note: proof?.note, photos: await photos.views(proof?.photoIds ?? []), location: proof?.location }
          : { method: 'transfer' as const }),
      })),
    );
    return {
      requestId: r.id,
      code: r.code,
      status: r.status,
      amountVnd: r.amountVnd,
      receivedVnd: r.receivedVnd,
      remainingVnd: r.remainingVnd,
      overVnd: r.overVnd,
      qrAmountVnd: r.qrAmountVnd,
      bank: r.bank,
      paidAt: r.paidAt,
      transactions,
    };
  }

  return {
    async create(user: AuthUser, projectId: string, body: ChangeOrderInput) {
      const p = await active(user, projectId);
      const priced = await price(p, body);
      const seq = (await store.changeOrders.listByProject(p.id)).length + 1;
      return store.changeOrders.create({
        projectId: p.id,
        seq,
        status: 'draft',
        kind: body.kind ?? 'items',
        reason: body.reason,
        photoIds: await photos.attach(p.id, body.photoIds, CO_PHOTO_KINDS),
        ...priced,
        createdBy: user.uid,
      });
    },

    async update(user: AuthUser, id: string, body: ChangeOrderInput) {
      const co = await load(id);
      const p = await active(user, co.projectId);
      if (co.status !== 'draft') throw new AppError('INVALID_TRANSITION', `Phát sinh '${co.status}' không sửa được`);
      if ((co.kind ?? 'items') !== (body.kind ?? 'items')) {
        throw new AppError('CONFLICT', 'Không thể đổi loại phát sinh khi sửa nháp');
      }
      const photoIds = await photos.attach(p.id, body.photoIds, CO_PHOTO_KINDS);
      return store.changeOrders.updateDraft(co.id, { reason: body.reason, photoIds, ...(await price(p, body)) });
    },

    async list(user: AuthUser, projectId: string) {
      const p = await projectForUser(store, user, projectId);
      return Promise.all(
        (await store.changeOrders.listByProject(p.id))
          .filter((c) => user.role === 'contractor' || c.status !== 'draft')
          .sort((a, b) => b.seq - a.seq)
          .map(async (c) => ({
            ...c,
            ...(user.role === 'client' ? { warnings: [] } : {}),
            photos: await photos.views(c.photoIds ?? []),
            ...(c.kind === 'manual' && c.exportedAt && c.transferRequestId
              ? { payment: await paymentFor(p.id, c.transferRequestId) }
              : {}),
          })),
      );
    },

    async send(user: AuthUser, id: string) {
      const co = await load(id);
      await active(user, co.projectId);
      if (co.kind === 'manual') throw new AppError('INVALID_TRANSITION', 'Phát sinh nhập số tiền phải Xuất, không gửi duyệt');
      assertTransition(CHANGE_ORDER_TRANSITIONS, co.status, 'sent');
      return store.changeOrders.updateDraft(co.id, { status: 'sent', sentAt: new Date().toISOString() });
    },

    async cancel(user: AuthUser, id: string) {
      const co = await load(id);
      await ownedProject(store, user, co.projectId);
      assertTransition(CHANGE_ORDER_TRANSITIONS, co.status, 'cancelled');
      if (co.status === 'draft') return store.changeOrders.updateDraft(co.id, { status: 'cancelled' });
      return store.changeOrders.updateIfStatus(co.id, 'sent', { status: 'cancelled' });
    },

    /** G4 [2], [3]: Xuất nháp nhập số tiền, chỉ báo yêu cầu thanh toán sau khi transaction thành công. */
    async export(user: AuthUser, id: string) {
      const result = await store.transaction(async (s) => {
        const co = await load(id, s);
        const p = await active(user, co.projectId, s);
        if (co.kind !== 'manual' || co.status !== 'draft') {
          throw new AppError('INVALID_TRANSITION', 'Chỉ xuất được phát sinh nhập số tiền đang ở trạng thái nháp');
        }
        transfers.requireAccountFor(p.contractorId);
        const now = new Date().toISOString();
        const done = await s.changeOrders.updateDraft(id, {
          status: 'approved', sentAt: now, respondedAt: now, exportedAt: now,
        });
        const { milestone } = await applyApproved(s, p, done);
        if (!milestone) throw new AppError('INTERNAL', 'Phát sinh nhập số tiền chưa có đợt thu');
        const summary = Array.from(done.title ?? done.reason).slice(0, 80).join('');
        const request = await transfers.createForMilestone(s, {
          projectId: p.id,
          milestoneId: milestone.id,
          createdBy: p.contractorId,
          amountVnd: milestone.amountVnd,
          description: `${milestone.name}: ${summary}`,
        });
        const order = await s.changeOrders.update(id, { transferRequestId: request.id });
        return { order, request };
      });
      transfers.notifyRequest(result.request);
      return result.order;
    },

    /** F1 [3]: thợ chỉ xác nhận duyệt thay, không từ chối thay. */
    async respond(user: AuthUser, id: string, to: 'approved' | 'rejected', body: z.infer<typeof RespondBody>) {
      const co = await load(id);
      const { project: p, onBehalf } = await resolveConfirmer(store, user, co.projectId, body.onBehalf);
      if (onBehalf && to !== 'approved') throw new AppError('VALIDATION_ERROR', 'Chỉ khách được từ chối');
      assertTransition(CHANGE_ORDER_TRANSITIONS, co.status, to);
      if (to === 'approved' && !ACTIVE.includes(p.status)) {
        throw new AppError('CONFLICT', `Dự án đang '${p.status}', không duyệt phát sinh`);
      }
      // Trạng thái + giá trị HĐ + đợt thu ghi trong 1 transaction.
      return store.transaction(async (s) => {
        const done = await s.changeOrders.updateIfStatus(co.id, 'sent', {
          status: to,
          respondedAt: onBehalf?.confirmedAt ?? new Date().toISOString(),
          clientNote: onBehalf ? undefined : body.note,
          onBehalf,
        });
        const order = to === 'approved' ? (await applyApproved(s, p, done)).order : done;
        return { ...order, warnings: [] };
      });
    },
  };
}
