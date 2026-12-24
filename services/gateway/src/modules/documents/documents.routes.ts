import type { FastifyInstance, FastifyReply } from 'fastify';
import type { Deps } from '../../deps.js';
import { projectForUser } from '../../shared/access.js';
import { requireUser, type AuthUser } from '../../shared/auth.js';
import { snakeize } from '../../shared/case.js';
import { AppError } from '../../shared/errors.js';
import type { OnBehalf, Project, Quote } from '../../store/types.js';
import { paymentsService } from '../payments/payments.service.js';
import { quotesService } from '../quotes/quotes.service.js';

type P = { Params: { id: string } };

/**
 * E6, H2: tải PDF. Gateway kiểm quyền + gom dữ liệu đã lưu, estimator dựng PDF (không tính tiền mới).
 * Thợ chủ hoặc khách đã chấp nhận lời mời; khách không tải được báo giá nháp.
 */
export async function documentsRoutes(app: FastifyInstance, deps: Deps) {
  const { store, python, files } = deps;
  const quotes = quotesService(deps);
  const payments = paymentsService(deps);

  async function parties(p: Project) {
    const c = await store.clients.get(p.clientId);
    const t = await store.contractors.get(p.contractorId);
    return {
      project: { name: p.name, address: p.address },
      // A2: hồ sơ thợ; chưa có hồ sơ thì in uid. Logo: URL gốc ký 10 phút cho estimator tải.
      contractor: t
        ? {
            name: t.companyName ?? t.displayName,
            representative: t.companyName ? t.displayName : undefined,
            phone: t.phoneE164,
            email: t.emailLower,
            address: t.address,
            taxCode: t.taxCode,
            logoUrl: t.logo ? files.originalUrl(t.logo, 600).url : undefined,
          }
        : { name: p.contractorId },
      client: { name: c?.name ?? 'Khách hàng', phone: c?.phoneE164, email: c?.emailLower },
    };
  }

  /** F1 [3]: PDF chỉ cần ngày đồng ý, không chuyển ghi chú, ảnh hay uid sang estimator. */
  function confirmation(value?: OnBehalf) {
    return value && { confirmedOn: value.confirmedOn };
  }

  /** C2 [2.3], F1 [3]: dữ liệu báo giá dùng chung cho PDF báo giá và hợp đồng. */
  function quoteInfo(q: Quote) {
    const { version, status, priceTier, amountVnd, totals, lines, terms, sentAt, validUntil, approvedAt, snapshotHash } = q;
    return { version, status, priceTier, amountVnd, totals, lines, terms, warnings: [], sentAt, validUntil, approvedAt, snapshotHash,
      onBehalf: confirmation(q.onBehalf) };
  }

  function send(reply: FastifyReply, pdf: Buffer, filename: string) {
    return reply
      .header('content-type', 'application/pdf')
      .header('content-disposition', `attachment; filename="${filename}"`)
      .send(pdf);
  }

  async function contractQuote(user: AuthUser, projectId: string) {
    const p = await projectForUser(store, user, projectId);
    const q = p.contract ? await store.quotes.get(p.contract.quoteId) : undefined;
    if (!q) throw new AppError('CONFLICT', 'Dự án chưa có hợp đồng (báo giá đã duyệt)');
    return { p, q };
  }

  app.get<P>('/v1/quotes/:id/pdf', async (req, reply) => {
    const user = requireUser(req, 'contractor', 'client');
    const q = await quotes.get(user, req.params.id);
    const p = (await store.projects.get(q.projectId))!;
    const pdf = await python.renderDocument('quote', snakeize({ ...(await parties(p)), quote: quoteInfo(q) }));
    return send(reply, pdf, `bao-gia-v${q.version}.pdf`);
  });

  app.get<P>('/v1/projects/:id/contract.pdf', async (req, reply) => {
    const user = requireUser(req, 'contractor', 'client');
    const { p, q } = await contractQuote(user, req.params.id);
    const milestones = await payments.list(user, p.id);
    const changeOrders = (await store.changeOrders.listByProject(p.id))
      .filter((c) => c.status === 'approved')
      .map(({ seq, reason, deltaVnd, onBehalf }) => ({ seq, reason, deltaVnd, onBehalf: confirmation(onBehalf) }));
    const pdf = await python.renderDocument(
      'contract',
      snakeize({
        ...(await parties(p)),
        quote: quoteInfo(q),
        contract: p.contract,
        milestones: milestones.map(({ seq, name, percent, amountVnd, status, dueAt, onBehalf }) => ({
          seq, name, percent, amountVnd, status, dueAt, onBehalf: confirmation(onBehalf),
        })),
        changeOrders,
      }),
    );
    return send(reply, pdf, 'hop-dong.pdf');
  });

  app.get<P>('/v1/projects/:id/acceptance.pdf', async (req, reply) => {
    const user = requireUser(req, 'contractor', 'client');
    const { p } = await contractQuote(user, req.params.id);
    const items = (await store.punchItems.listByProject(p.id)).sort((a, b) => a.seq - b.seq);
    const pdf = await python.renderDocument(
      'acceptance',
      snakeize({
        ...(await parties(p)),
        status: p.status,
        progressPct: p.progress?.overallPct,
        handedOverAt: p.handedOverAt,
        handoverOnBehalf: confirmation(p.handoverOnBehalf),
        warrantyUntil: p.warrantyUntil,
        contractTotalVnd: p.contract?.totalVnd ?? p.contract?.amountVnd,
        punchItems: items.map(({ seq, note, location, status, fixNote }) => ({ seq, note, location, status, fixNote })),
      }),
    );
    return send(reply, pdf, 'bien-ban-nghiem-thu.pdf');
  });
}
