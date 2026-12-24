import type { Deps } from '../../deps.js';
import { clientProject, ownedProject, projectForUser } from '../../shared/access.js';
import type { AuthUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { assertTransition, type Transitions } from '../../shared/state-machine.js';
import type {
  ChangeOrder,
  Milestone,
  MilestoneStatus,
  MilestoneTrigger,
  Project,
  ProjectStatus,
  Quote,
} from '../../store/types.js';
import { photosService } from '../photos/photos.service.js';
import { moveProject } from '../projects/projects.transitions.js';
import { workDay, type ProgressInput } from './progress.schema.js';

/** docs/01-requirements/state-machines.md#đợt-thanh-toán-payment_milestone */
export const MILESTONE_TRANSITIONS: Transitions<MilestoneStatus> = {
  upcoming: ['due', 'waived'],
  // G4 [3]: chỉ hệ thống chuyển thẳng sang confirmed khi đối soát chuyển khoản đủ tiền.
  due: ['client_paid', 'overdue', 'waived', 'confirmed'],
  overdue: ['client_paid', 'waived', 'confirmed'],
  client_paid: ['confirmed'],
};

/** Đợt đến hạn bao lâu thì quá hạn. */
export const PAY_WITHIN_DAYS = 7;

const ORDER: ProjectStatus[] = ['surveying', 'quoted', 'contracted', 'in_progress', 'acceptance', 'warranty', 'closed'];

function reached(t: MilestoneTrigger, p: Project): boolean {
  if (t.type === 'signing') return Boolean(p.contract);
  if (t.type === 'progress') return Number(p.progress?.overallPct ?? 0) >= t.percent;
  return ORDER.indexOf(p.status) >= ORDER.indexOf(t.status);
}

/** G1 (mở đợt), G2 (khách báo đã trả → thợ xác nhận), G3 (giữ lại bảo hành), F1 (tiến độ). */
export function paymentsService(deps: Deps) {
  const { store, python } = deps;
  /** Mở các đợt đã tới mốc; đợt quá hạn → overdue. Gọi sau mỗi lần dự án đổi tiến độ / trạng thái. */
  async function evaluate(projectId: string): Promise<Milestone[]> {
    const p = (await store.projects.get(projectId))!;
    const now = new Date();
    const out: Milestone[] = [];
    for (const m of await store.milestones.listByProject(projectId)) {
      let cur = m;
      if (cur.status === 'upcoming' && reached(cur.trigger, p)) {
        assertTransition(MILESTONE_TRANSITIONS, cur.status, 'due');
        cur = await store.milestones.update(cur.id, {
          status: 'due',
          dueAt: new Date(now.getTime() + PAY_WITHIN_DAYS * 86_400_000).toISOString(),
        });
      }
      if (cur.status === 'due' && cur.dueAt && cur.dueAt < now.toISOString()) {
        assertTransition(MILESTONE_TRANSITIONS, cur.status, 'overdue');
        cur = await store.milestones.update(cur.id, { status: 'overdue' });
      }
      out.push(cur);
    }
    return out.sort((a, b) => a.seq - b.seq);
  }

  /** Trọng số tiến độ = giá trị từng dòng (trực tiếp phí, cùng mức giá đã ký) lấy từ dự toán. */
  async function lineWeights(q: Quote): Promise<number[]> {
    const e = await store.estimates.get(q.estimateId);
    return q.lines.map((_, i) => e?.result.lines[i]?.directCost[q.priceTier] ?? 0);
  }

  async function approvedQuote(p: Project): Promise<Quote> {
    const q = p.contract ? await store.quotes.get(p.contract.quoteId) : undefined;
    if (!q) throw new AppError('CONFLICT', 'Dự án chưa có hợp đồng (báo giá đã duyệt)');
    return q;
  }

  async function loadMilestone(id: string) {
    const m = await store.milestones.get(id);
    if (!m) throw new AppError('NOT_FOUND', 'Không tìm thấy đợt thanh toán');
    await evaluate(m.projectId);
    return (await store.milestones.get(id))!;
  }

  /**
   * F3: phát sinh giảm đã duyệt → trừ vào các đợt CHƯA TRẢ (upcoming | due | overdue): đợt thường từ đợt sau
   * về trước, rồi tới đợt giữ bảo hành. Estimator trừ (mỗi đợt ≥ 0); đợt về 0 → waived. Không đủ thì phần còn
   * lại là tiền thợ hoàn cho khách (refundVnd). Gọi trong transaction của việc duyệt phát sinh.
   */
  async function deductChangeOrder(co: ChangeOrder): Promise<NonNullable<ChangeOrder['deduction']>> {
    if (co.deltaVnd >= 0) throw new AppError('VALIDATION_ERROR', 'Chỉ trừ đợt cho phát sinh giảm');
    const unpaid = (await store.milestones.listByProject(co.projectId))
      .filter((m) => m.status === 'upcoming' || m.status === 'due' || m.status === 'overdue')
      .sort((a, b) => Number(a.retention ?? false) - Number(b.retention ?? false) || b.seq - a.seq);
    const r = await python.paymentsDeduct({ amounts_vnd: unpaid.map((m) => m.amountVnd), deduct_vnd: -co.deltaVnd });
    const now = new Date().toISOString();
    const touched: { milestoneId: string; seq: number; amountVnd: number }[] = [];
    for (const [i, m] of unpaid.entries()) {
      const taken = r.deducted_vnd[i]!;
      if (taken === 0) continue;
      const amountVnd = r.amounts_vnd[i]!;
      if (amountVnd === 0) assertTransition(MILESTONE_TRANSITIONS, m.status, 'waived');
      await store.milestones.update(m.id, {
        amountVnd,
        originalAmountVnd: m.originalAmountVnd ?? m.amountVnd,
        adjustments: [...(m.adjustments ?? []), { changeOrderId: co.id, changeOrderSeq: co.seq, amountVnd: -taken, at: now }],
        ...(amountVnd === 0 ? { status: 'waived' as const } : {}),
      });
      touched.push({ milestoneId: m.id, seq: m.seq, amountVnd: -taken });
    }
    return { appliedVnd: -co.deltaVnd - r.remaining_vnd, refundVnd: r.remaining_vnd, milestones: touched };
  }

  /** Kèm ảnh chuyển khoản để app hiện (thu nhỏ + gốc ký 1 giờ). */
  async function withProof(m: Milestone) {
    return { ...m, proofPhotos: await photosService(deps).views(m.proofPhotoIds ?? []) };
  }

  return {
    evaluate,
    deductChangeOrder,

    /** Hook khi báo giá được duyệt: sinh lịch đợt theo điều khoản, tiền do estimator chia. */
    async onApproved(q: Quote, p: Project) {
      const plan = q.terms.paymentPlan;
      const { amounts_vnd } = await python.paymentsSchedule({
        total_vnd: q.amountVnd,
        percents: plan.map((x) => String(x.percent)),
      });
      for (const [i, x] of plan.entries()) {
        await store.milestones.create({
          projectId: p.id,
          quoteId: q.id,
          seq: i + 1,
          name: x.name,
          percent: x.percent,
          amountVnd: amounts_vnd[i]!,
          trigger: x.trigger,
          ...(x.retention ? { retention: true } : {}),
          status: 'upcoming',
          proofPhotoIds: [],
        });
      }
      await evaluate(p.id);
    },

    async list(user: AuthUser, projectId: string) {
      const p = await projectForUser(store, user, projectId);
      return Promise.all((await evaluate(p.id)).map(withProof));
    },

    /** G2: khách báo đã chuyển tiền (kèm ảnh chuyển khoản kind 'payment' / ghi chú). */
    async pay(user: AuthUser, id: string, body: { note?: string; proofPhotoIds: string[] }) {
      const m = await loadMilestone(id);
      await clientProject(store, user, m.projectId);
      assertTransition(MILESTONE_TRANSITIONS, m.status, 'client_paid');
      const proofPhotoIds = await photosService(deps).attach(m.projectId, body.proofPhotoIds, ['payment']);
      return withProof(
        await store.milestones.update(m.id, {
          status: 'client_paid',
          paidAt: new Date().toISOString(),
          paidNote: body.note,
          proofPhotoIds,
        }),
      );
    },

    /** G2, G4 [3]: xác nhận tay vẫn cần khách báo đã trả trước. */
    async confirm(user: AuthUser, id: string) {
      const m = await loadMilestone(id);
      await ownedProject(store, user, m.projectId);
      if (m.status !== 'client_paid') throw new AppError('INVALID_TRANSITION', 'Chỉ xác nhận tay khi khách đã báo trả tiền');
      assertTransition(MILESTONE_TRANSITIONS, m.status, 'confirmed');
      return store.milestones.update(m.id, { status: 'confirmed', confirmedAt: new Date().toISOString() });
    },

    /** F1 [1]: trả nhãn theo id ảnh và suy ngày làm cho nhật ký trước migration 0034. */
    async getProgress(user: AuthUser, projectId: string) {
      const p = await projectForUser(store, user, projectId);
      const q = await approvedQuote(p);
      const cur = new Map((p.progress?.lines ?? []).map((l) => [l.index, l.percent]));
      return {
        overallPct: p.progress?.overallPct ?? '0.00',
        updatedAt: p.progress?.updatedAt ?? null,
        lines: q.lines.map((l, index) => ({ index, ...l, percent: cur.get(index) ?? 0 })),
        history: await Promise.all(
          (await store.progressUpdates.listByProject(p.id))
            .sort((a, b) => b.createdAt.localeCompare(a.createdAt))
            .map(async ({ photoTags = [], ...u }) => {
              const photos = await photosService(deps).views(u.photoIds ?? []);
              return {
                ...u,
                workDate: u.workDate ?? workDay.format(new Date(u.createdAt)),
                workers: u.workers ?? null,
                photos: photos.map((photo) => {
                  const tag = photoTags.find((t) => t.photoId === photo.id);
                  return {
                    ...photo,
                    lineIndex: tag?.lineIndex ?? null,
                    taskId: tag?.taskId ?? null,
                    stage: tag?.stage ?? null,
                  };
                }),
              };
            }),
        ),
      };
    },

    /** F1 [1]: chỉ tính % chung và xét chuyển trạng thái, mở đợt khi có dòng tiến độ. */
    async updateProgress(user: AuthUser, projectId: string, body: ProgressInput) {
      let p = await ownedProject(store, user, projectId);
      const journalOnly = body.lines.length === 0;
      if (!['contracted', 'in_progress'].includes(p.status) && !(journalOnly && p.status === 'acceptance')) {
        throw new AppError('CONFLICT', `Dự án đang '${p.status}', không cập nhật tiến độ`);
      }
      const q = await approvedQuote(p);
      for (const { lineIndex } of body.photoTags) {
        if (lineIndex !== undefined && lineIndex >= q.lines.length) {
          throw new AppError('VALIDATION_ERROR', `Không có hạng mục số ${lineIndex}`);
        }
      }
      const entry = {
        projectId: p.id,
        changes: body.lines,
        workDate: body.workDate ?? workDay.format(new Date()),
        workers: body.workers,
        note: body.note,
        photoIds: await photosService(deps).attach(p.id, body.photoIds, ['progress']),
        photoTags: body.photoTags,
        createdBy: user.uid,
      };
      if (journalOnly) {
        await store.progressUpdates.create({ ...entry, overallPct: p.progress?.overallPct ?? '0.00' });
        return this.getProgress(user, p.id);
      }
      const cur = new Map((p.progress?.lines ?? []).map((l) => [l.index, l.percent]));
      for (const l of body.lines) {
        if (l.index >= q.lines.length) throw new AppError('VALIDATION_ERROR', `Không có hạng mục số ${l.index}`);
        cur.set(l.index, l.percent);
      }
      const weights = await lineWeights(q);
      const { overall_pct } = await python.progressOverall({
        lines: weights.map((w, i) => ({ weight_vnd: w, percent: String(cur.get(i) ?? 0) })),
      });
      const now = new Date().toISOString();
      // Tiến độ + nhật ký + trạng thái dự án + mở đợt: 1 transaction.
      await store.transaction(async (s) => {
        if (p.status === 'contracted') p = await moveProject(s, p, 'in_progress');
        p = await s.projects.update(p.id, {
          progress: {
            lines: [...cur.entries()].map(([index, percent]) => ({ index, percent })).sort((a, b) => a.index - b.index),
            overallPct: overall_pct,
            updatedAt: now,
          },
        });
        await s.progressUpdates.create({ ...entry, overallPct: overall_pct });
        if (Number(overall_pct) >= 100) p = await moveProject(s, p, 'acceptance');
        await paymentsService({ ...deps, store: s }).evaluate(p.id);
      });
      return this.getProgress(user, p.id);
    },
  };
}
