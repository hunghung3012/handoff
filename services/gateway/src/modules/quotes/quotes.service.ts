import type { z } from 'zod';
import type { Deps } from '../../deps.js';
import { ownedProject, projectForUser } from '../../shared/access.js';
import { resolveConfirmer } from '../../shared/on-behalf.js';
import type { AuthUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { sha256 } from '../../shared/hash.js';
import { assertTransition, type Transitions } from '../../shared/state-machine.js';
import type { Estimate, Project, Quote, QuoteLineMaterial, QuoteStatus, QuoteTerms } from '../../store/types.js';
import { moveProject } from '../projects/projects.transitions.js';
import { CreateQuoteBody, DEFAULT_TERMS, RespondBody, ReviseQuoteBody, SendQuoteBody, Terms, UpdateQuoteBody } from './quotes.schema.js';

/** docs/01-requirements/state-machines.md#báo-giá-quote */
export const QUOTE_TRANSITIONS: Transitions<QuoteStatus> = {
  draft: ['sent'],
  sent: ['approved', 'rejected', 'revision_requested', 'expired'],
  approved: ['superseded'],
};

/** Trạng thái được "sửa lại" thành version mới. */
const REVISABLE: QuoteStatus[] = ['revision_requested', 'rejected', 'expired'];
const OPEN: QuoteStatus[] = ['draft', 'sent'];

/** Phần được khoá khi duyệt. Đổi bất cứ thứ gì trong đây = hash khác. */
export function snapshotOf(q: Quote) {
  const { projectId, version, estimateId, priceTier, lines, totals, terms, amountVnd, sentAt, validUntil } = q;
  return { projectId, version, estimateId, priceTier, lines, totals, terms, amountVnd, sentAt, validUntil };
}

/** Hook sau khi duyệt (bước thanh toán gắn vào đây để sinh lịch đợt). */
export type OnApproved = (q: Quote, p: Project, s: Deps['store']) => Promise<void>;

/** C2 [2.3]: tài nguyên nội bộ không vào QuoteLine. Ẩn cả cảnh báo lưu từ bản cũ khi trả khách. */
function visibleQuote(user: AuthUser, q: Quote): Quote {
  return user.role === 'client' ? { ...q, warnings: [] } : q;
}

/** E1, E3, E5: lập báo giá từ dự toán, gửi, version, khách duyệt/từ chối/yêu cầu sửa, khoá snapshot. */
export function quotesService({ store }: Deps, onApproved: OnApproved = async () => {}) {
  function mergeTerms(base: QuoteTerms, patch: z.infer<typeof UpdateQuoteBody>['terms']): QuoteTerms {
    // DEFAULT_TERMS trước: báo giá lưu từ trước khi có trường mới (tên, lời giới thiệu, ngày) vẫn đủ trường.
    const terms = { ...DEFAULT_TERMS, ...base, ...patch };
    if (terms.schedule === null) delete terms.schedule;
    return Terms.parse(terms);
  }

  async function estimateFor(p: Project, estimateId: string): Promise<Estimate> {
    const e = await store.estimates.get(estimateId);
    if (!e || e.projectId !== p.id) throw new AppError('NOT_FOUND', 'Không tìm thấy dự toán của dự án này');
    return e;
  }

  /** C1: sản phẩm đã chọn trong dòng dự toán → thông tin in lên báo giá (bỏ đơn giá, giữ nguồn giá). */
  function chosenMaterials(resources: unknown[]): QuoteLineMaterial[] {
    const out: QuoteLineMaterial[] = [];
    for (const r of resources as { id: string; material?: Record<string, unknown> | null }[]) {
      const m = r.material;
      if (!m) continue;
      out.push({
        resourceId: r.id,
        name: String(m.name),
        ...(m.brand ? { brand: String(m.brand) } : {}),
        ...(m.spec ? { spec: String(m.spec) } : {}),
        ...(m.sizeLabel ? { sizeLabel: String(m.sizeLabel) } : {}),
        ...(m.category ? { category: String(m.category) } : {}),
        source: String(m.source),
        custom: Boolean(m.custom),
        verified: Boolean(m.verified),
      });
    }
    return out;
  }

  /** Sao chép (snapshot) dòng + tổng của dự toán vào báo giá: dự toán sau này đổi không ảnh hưởng. */
  function fromEstimate(e: Estimate, tier: Quote['priceTier']) {
    return {
      estimateId: e.id,
      lines: e.result.lines.map(({ room, surface, work, normCode, normName, label, quantity, unit, resources }) => {
        const materials = chosenMaterials(resources);
        return {
          room, surface, work, normCode, normName, ...(label ? { label } : {}), quantity, unit,
          ...(materials.length ? { materials } : {}),
        };
      }),
      totals: e.result.totals,
      warnings: e.result.warnings,
      priceTier: tier,
      amountVnd: e.result.totals.total[tier],
    };
  }

  async function nextVersion(projectId: string, s = store) {
    const all = await s.quotes.listByProject(projectId);
    return all.reduce((m, q) => Math.max(m, q.version), 0) + 1;
  }

  /** F1 [3]: kiểm tra hết hạn khi đọc, giữ kết quả nếu yêu cầu khác đã chuyển trạng thái. */
  async function refresh(q: Quote): Promise<Quote> {
    if (q.status === 'sent' && q.validUntil && q.validUntil < new Date().toISOString()) {
      assertTransition(QUOTE_TRANSITIONS, q.status, 'expired');
      return store.quotes.updateIfStatus(q.id, 'sent', { status: 'expired' }, 'reload');
    }
    return q;
  }

  async function load(id: string) {
    const q = await store.quotes.get(id);
    if (!q) throw new AppError('NOT_FOUND', 'Không tìm thấy báo giá');
    return refresh(q);
  }

  /** Khách không thấy bản nháp. */
  function visible(user: AuthUser, q: Quote) {
    return user.role === 'contractor' || q.status !== 'draft';
  }

  async function assertNoOpenOrApproved(projectId: string) {
    const all = await Promise.all((await store.quotes.listByProject(projectId)).map(refresh));
    if (all.some((q) => q.status === 'approved')) {
      throw new AppError('CONFLICT', 'Dự án đã có báo giá được duyệt: thay đổi bây giờ là phát sinh');
    }
    const open = all.find((q) => OPEN.includes(q.status));
    if (open) throw new AppError('CONFLICT', `Đang có báo giá v${open.version} (${open.status}) chưa xong`);
  }

  /** F1 [3]: chỉ thao tác đầu tiên trên bản sent được ghi, kể cả khi thợ đang sửa. */
  async function respond(user: AuthUser, id: string, to: QuoteStatus, body: z.infer<typeof RespondBody>) {
    const q = await load(id);
    const { project: p, onBehalf } = await resolveConfirmer(store, user, q.projectId, body.onBehalf);
    assertTransition(QUOTE_TRANSITIONS, q.status, to);
    const now = onBehalf?.confirmedAt ?? new Date().toISOString();
    if (to !== 'approved') {
      if (onBehalf) throw new AppError('VALIDATION_ERROR', 'Chỉ khách được từ chối hoặc yêu cầu sửa');
      return visibleQuote(user, await store.quotes.updateIfStatus(q.id, 'sent', { status: to, respondedAt: now, clientNote: body.note }));
    }
    // Duyệt: khoá snapshot, bản duyệt trước (nếu có) → superseded, dự án → contracted, sinh đợt thanh toán.
    // Tất cả trong 1 transaction: lỗi ở bước nào (vd. estimator không chạy) thì không ghi gì.
    return store.transaction(async (s) => {
      for (const other of await s.quotes.listByProject(p.id)) {
        if (other.id !== q.id && other.status === 'approved') {
          assertTransition(QUOTE_TRANSITIONS, other.status, 'superseded');
          await s.quotes.update(other.id, { status: 'superseded' });
        }
      }
      const approved = await s.quotes.updateIfStatus(q.id, 'sent', {
        status: 'approved',
        respondedAt: now,
        approvedAt: now,
        approvedBy: user.uid,
        clientNote: onBehalf ? undefined : body.note,
        onBehalf,
        snapshotHash: sha256(snapshotOf(q)),
      });
      const moved = await moveProject(s, p, 'contracted');
      const signed = await s.projects.update(moved.id, {
        contract: { quoteId: q.id, amountVnd: q.amountVnd, signedAt: now },
      });
      await onApproved(approved, signed, s);
      return visibleQuote(user, approved);
    });
  }

  return {
    async create(user: AuthUser, projectId: string, body: z.infer<typeof CreateQuoteBody>) {
      const p = await ownedProject(store, user, projectId);
      if (!['surveying', 'quoted'].includes(p.status)) {
        throw new AppError('CONFLICT', `Dự án đang '${p.status}', không lập báo giá mới`);
      }
      await assertNoOpenOrApproved(p.id);
      const e = await estimateFor(p, body.estimateId);
      return store.quotes.create({
        projectId: p.id,
        version: await nextVersion(p.id),
        status: 'draft',
        ...fromEstimate(e, body.priceTier),
        terms: mergeTerms(DEFAULT_TERMS, body.terms),
        createdBy: user.uid,
      });
    },

    async list(user: AuthUser, projectId: string) {
      const p = await projectForUser(store, user, projectId);
      const all = await Promise.all((await store.quotes.listByProject(p.id)).map(refresh));
      return all.filter((q) => visible(user, q)).map((q) => visibleQuote(user, q)).sort((a, b) => b.version - a.version);
    },

    /**
     * Tab Báo giá (app cũ: tab Proposals): mọi báo giá của mọi dự án mình thấy, mới nhất trước, kèm tên dự án.
     * Thợ: dự án của mình. Khách: dự án đã chấp nhận lời mời (không thấy nháp).
     */
    async listAll(user: AuthUser) {
      const projects =
        user.role === 'contractor' ? await store.projects.listByContractor(user.uid) : await store.projects.listByClientUid(user.uid);
      const all = await Promise.all(
        projects.map(async (p) =>
          (await Promise.all((await store.quotes.listByProject(p.id)).map(refresh)))
            .filter((q) => visible(user, q))
            .map((q) => ({ ...visibleQuote(user, q), projectName: p.name, projectAddress: p.address, projectStatus: p.status })),
        ),
      );
      return all.flat().sort((a, b) => b.createdAt.localeCompare(a.createdAt));
    },

    async get(user: AuthUser, id: string) {
      const q = await load(id);
      await projectForUser(store, user, q.projectId);
      if (!visible(user, q)) throw new AppError('NOT_FOUND', 'Không tìm thấy báo giá');
      return visibleQuote(user, q);
    },

    /** Chỉ bản nháp sửa được. */
    async update(user: AuthUser, id: string, body: z.infer<typeof UpdateQuoteBody>) {
      const q = await load(id);
      const p = await ownedProject(store, user, q.projectId);
      if (q.status !== 'draft') {
        throw new AppError('INVALID_TRANSITION', `Báo giá '${q.status}' không sửa được: tạo version mới`);
      }
      const tier = body.priceTier ?? q.priceTier;
      const e = await estimateFor(p, body.estimateId ?? q.estimateId);
      return store.quotes.updateIfStatus(q.id, 'draft', { ...fromEstimate(e, tier), terms: mergeTerms(q.terms, body.terms) });
    },

    /** C2 [2.3]: yêu cầu xác nhận trước mọi thay đổi trạng thái khi còn giá ước tính. */
    async send(user: AuthUser, id: string, body: z.infer<typeof SendQuoteBody> = {}) {
      const q = await load(id);
      const p = await ownedProject(store, user, q.projectId);
      assertTransition(QUOTE_TRANSITIONS, q.status, 'sent');
      if (!body.acknowledgeEstimated) {
        const { estimatedResources } = (await estimateFor(p, q.estimateId)).result;
        if (estimatedResources?.length) {
          throw new AppError('CONFLICT', 'Cần xem lại đơn giá ước tính trước khi gửi', { estimatedResources });
        }
      }
      const now = new Date();
      const validUntil = new Date(now.getTime() + q.terms.validDays * 86_400_000).toISOString();
      const sent = await store.quotes.updateIfStatus(q.id, 'draft', { status: 'sent', sentAt: now.toISOString(), validUntil });
      if (p.status === 'surveying') await moveProject(store, p, 'quoted');
      return sent;
    },

    /** F1 [3]: thu hồi bản sent và tạo nháp kế tiếp trong cùng transaction. */
    async revise(user: AuthUser, id: string, body: z.infer<typeof ReviseQuoteBody>) {
      const q = await load(id);
      const p = await ownedProject(store, user, q.projectId);
      if (q.status !== 'sent' && !REVISABLE.includes(q.status)) {
        throw new AppError('INVALID_TRANSITION', `Không thể sửa lại báo giá '${q.status}'`);
      }
      if (q.status !== 'sent') await assertNoOpenOrApproved(p.id);
      const e = await estimateFor(p, body.estimateId ?? q.estimateId);
      const draft = {
        projectId: p.id,
        status: 'draft' as const,
        ...fromEstimate(e, body.priceTier ?? q.priceTier),
        terms: mergeTerms(q.terms, body.terms),
        previousId: q.id,
        createdBy: user.uid,
      };
      return store.transaction(async (s) => {
        if (q.status === 'sent') {
          assertTransition(QUOTE_TRANSITIONS, q.status, 'revision_requested');
          await s.quotes.updateIfStatus(q.id, 'sent', {
            status: 'revision_requested', revisedBy: 'contractor', respondedAt: new Date().toISOString(),
          });
        }
        return s.quotes.create({ ...draft, version: await nextVersion(p.id, s) });
      });
    },

    approve: (u: AuthUser, id: string, b: z.infer<typeof RespondBody>) => respond(u, id, 'approved', b),
    reject: (u: AuthUser, id: string, b: z.infer<typeof RespondBody>) => respond(u, id, 'rejected', b),
    requestRevision: (u: AuthUser, id: string, b: z.infer<typeof RespondBody>) =>
      respond(u, id, 'revision_requested', b),

    /** Kiểm tra bản đã duyệt còn nguyên vẹn (hash snapshot khớp). */
    async verify(user: AuthUser, id: string) {
      const q = await this.get(user, id);
      if (!q.snapshotHash) throw new AppError('CONFLICT', 'Báo giá chưa được duyệt');
      return { snapshotHash: q.snapshotHash, intact: sha256(snapshotOf(q)) === q.snapshotHash };
    },
  };
}
