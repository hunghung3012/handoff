import { randomUUID } from 'node:crypto';
import QRCode from 'qrcode';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { PlaceInput, toPlace } from '../../geo/place.js';
import { projectForUser } from '../../shared/access.js';
import type { AuthUser } from '../../shared/auth.js';
import { snakeize } from '../../shared/case.js';
import { AppError } from '../../shared/errors.js';
import { sha256 } from '../../shared/hash.js';
import { assertTransition, type Transitions } from '../../shared/state-machine.js';
import type { Store } from '../../store/store.js';
import type { BankTransaction, Overpayment, TransferRequest, TransferRequestStatus } from '../../store/types.js';
import { chatsService } from '../chats/chats.service.js';
import { MILESTONE_TRANSITIONS } from '../payments/payments.service.js';
import { photosService } from '../photos/photos.service.js';
import { envBankAccounts, requireAccount, type BankAccountSource, type IncomingTx } from './bank-feed.js';
import { findPaymentCode, generatePaymentCode } from './payment-code.js';
import { transferEventsFor, type TransferEvent, type TransferEventBus } from './transfer-events.js';
import { buildVietQr } from './vietqr.js';

/**
 * docs/01-requirements/state-machines.md#yêu-cầu-chuyển-khoản-transfer_request
 * Chuyển dư vẫn là 'paid' (phần thừa ghi ở overpayment), nên không có trạng thái riêng.
 */
export const TRANSFER_TRANSITIONS: Transitions<TransferRequestStatus> = {
  pending: ['partial', 'paid', 'cancelled'],
  partial: ['paid'],
};

export const CreateTransferBody = z.object({
  amountVnd: z.number().int().positive().max(100_000_000_000),
  description: z.string().trim().min(1).max(200),
});

export const SimulateBody = z.object({
  /** Nội dung chuyển khoản như khách gõ. */
  content: z.string().max(200),
  amountVnd: z.number().int().positive(),
  /** Gửi lại cùng id để thử chống trùng. Trống → id mới. */
  providerTxId: z.string().min(1).max(64).optional(),
  direction: z.enum(['in', 'out']).default('in'),
  /** Trống → tài khoản nhận đang cấu hình. */
  accountNumber: z.string().optional(),
});

export const AssignBody = z.object({ requestId: z.string().min(1) });

/** G4 [3]: số tiền trên QR chỉ nhận chuỗi chữ số thập phân. */
export const QrQuery = z.object({
  amount: z.string().regex(/^\d+$/).transform(Number).pipe(z.number().int().positive()).optional(),
});

/** G4 [2], [1]: mặc định nhận toàn bộ phần còn thiếu, địa điểm không bắt buộc. */
export const CashBody = z.object({
  full: z.boolean().default(true),
  amountVnd: z.number().int().positive().optional(),
  note: z.string().trim().max(500).optional(),
  photoIds: z.array(z.string().min(1)).max(5).default([]),
  location: PlaceInput.optional(),
});

/** G4 [2]: lấy số tiền từ yêu cầu đã đối soát hoặc kiểm tra số tiền thợ nhập. */
function cashAmount(r: TransferRequest, body: z.infer<typeof CashBody>) {
  if (r.status !== 'pending' && r.status !== 'partial') {
    throw new AppError('CONFLICT', 'Yêu cầu đã thanh toán đủ hoặc đã huỷ');
  }
  if (body.full) return r.remainingVnd;
  if (body.amountVnd === undefined) throw new AppError('VALIDATION_ERROR', 'Cần nhập số tiền mặt đã nhận');
  if (body.amountVnd > r.remainingVnd) throw new AppError('VALIDATION_ERROR', 'Số tiền vượt quá số còn thiếu');
  return body.amountVnd;
}

export const OverpaymentBody = z.object({
  /** refunded: thợ đã hoàn phần thừa cho khách | credited: trừ vào lần thanh toán sau. */
  action: z.enum(['refunded', 'credited']),
  note: z.string().trim().max(300).optional(),
});

export type WebhookResult = { duplicate: boolean; tx: BankTransaction; request?: TransferRequest };

type RequestInput = Pick<TransferRequest, 'createdBy' | 'amountVnd' | 'description' | 'projectId' | 'milestoneId'>;

const qrFor = (r: Pick<TransferRequest, 'bank' | 'code'>, amountVnd: number) =>
  buildVietQr({ bin: r.bank.bin, accountNo: r.bank.accountNo, amountVnd, content: r.code });

/** G4 [2]: yêu cầu VietQR độc lập hoặc gắn đợt thu, đối soát qua webhook ngân hàng. */
export function bankTransfersService(
  deps: Deps & { log?: Pick<Console, 'warn'> },
  accounts: BankAccountSource = envBankAccounts(deps.config),
  events: TransferEventBus = transferEventsFor(deps.store),
) {
  const { store, python, config, log = console } = deps;
  const chats = chatsService(deps);
  const prefix = config.PAYMENT_CODE_PREFIX;

  async function owned(user: AuthUser, id: string): Promise<TransferRequest> {
    const r = await store.transferRequests.get(id);
    if (!r || r.createdBy !== user.uid) throw new AppError('NOT_FOUND', 'Không tìm thấy yêu cầu chuyển khoản');
    return r;
  }

  /** G4 [3]: chỉ mở quyền đọc cho người xem được dự án, các thao tác ghi vẫn dùng owned. */
  async function readable(user: AuthUser, id: string): Promise<TransferRequest> {
    const r = await store.transferRequests.get(id);
    if (!r) throw new AppError('NOT_FOUND', 'Không tìm thấy yêu cầu chuyển khoản');
    if (r.createdBy === user.uid) return r;
    if (!r.projectId) {
      if (user.role === 'client') throw new AppError('FORBIDDEN', 'Yêu cầu chuyển khoản riêng của thợ');
      throw new AppError('NOT_FOUND', 'Không tìm thấy yêu cầu chuyển khoản');
    }
    await projectForUser(store, user, r.projectId);
    return r;
  }

  /** G4 [1]: đọc giao dịch sau khi kiểm tra quyền, trước khi lọc bằng chứng cho API hoặc biên nhận. */
  async function requestWithTransactions(user: AuthUser, id: string) {
    const request = await readable(user, id);
    const transactions = (await store.bankTransactions.listByRequest(id)).sort((a, b) => a.transactionAt.localeCompare(b.transactionAt));
    return { request, transactions };
  }

  /** G4 [3]: phát sau khi ghi xong, chỉ gửi thêm tới dự án của yêu cầu đã khớp. */
  function publish(channel: string, event: TransferEvent, projectId?: string) {
    events.publish(channel, event);
    if (projectId) events.publish(`project:${projectId}`, event);
  }

  /** G4 [3]: bên gọi có transaction phải đợi commit trước khi báo trạng thái. */
  function notifyRequest(r: TransferRequest) {
    publish(`user:${r.createdBy}`, { type: 'request', requestId: r.id, status: r.status }, r.projectId);
  }

  /** G4 [4], [1]: sau commit, báo SSE và gửi tin, chỉ kèm toạ độ và địa chỉ khi nhận tiền mặt. */
  async function notifyTransaction(tx: BankTransaction, r?: TransferRequest) {
    publish(`account:${tx.accountNumber}`, {
      type: 'transaction', txId: tx.id, match: tx.match, ...(tx.requestId ? { requestId: tx.requestId } : {}),
    }, r?.projectId);
    if (!r) return;
    notifyRequest(r);
    if (!r.projectId || tx.match !== 'matched') return;
    try {
      const orders = await store.changeOrders.listByProject(r.projectId);
      const order = orders.find((o) => o.transferRequestId === r.id);
      if (!order) throw new AppError('NOT_FOUND', 'Không tìm thấy phát sinh của yêu cầu thanh toán');
      const location = tx.proof?.location;
      await chats.postSystem(r.projectId, {
        type: 'payment',
        txId: tx.id,
        changeOrderId: order.id,
        label: `Phát sinh #${order.seq}`,
        title: order.title,
        amountVnd: tx.amountVnd,
        receivedVnd: r.receivedVnd,
        totalVnd: r.amountVnd,
        remainingVnd: r.remainingVnd,
        status: r.status,
        requestId: r.id,
        code: r.code,
        transactionAt: tx.transactionAt,
        ...(tx.provider === 'cash'
          ? {
              method: 'cash',
              note: tx.proof?.note,
              ...(location ? { location: { lat: location.lat, lng: location.lng, addressText: location.addressText } } : {}),
            }
          : { method: 'transfer', gateway: tx.gateway, referenceCode: tx.referenceCode }),
      });
    } catch (err) {
      // Tiền đã ghi và đối soát thành công. Lỗi chat không được làm webhook hay thao tác ghi tiền báo thất bại.
      log.warn({ err, txId: tx.id, requestId: r.id }, 'Không gửi được tin thanh toán vào chat');
    }
  }

  /** G4 [2]: dùng cùng cách cấp mã và dựng QR, ghi trên store của giao dịch gọi hàm. */
  async function createRequest(s: Store, input: RequestInput): Promise<TransferRequest> {
    const bank = requireAccount(accounts, input.createdBy);
    for (let attempt = 0; attempt < 5; attempt++) {
      const code = generatePaymentCode(prefix);
      if (await s.transferRequests.findByCode(code)) continue;
      return s.transferRequests.create({
        ...input,
        code,
        bank,
        qrPayload: qrFor({ bank, code }, input.amountVnd),
        qrAmountVnd: input.amountVnd,
        status: 'pending',
        receivedVnd: 0,
        remainingVnd: input.amountVnd,
        overVnd: 0,
      });
    }
    throw new AppError('CONFLICT', 'Không sinh được mã thanh toán mới, thử lại');
  }

  /**
   * G4 [2]: đối soát chuyển khoản và tiền mặt, xác nhận đợt thu trong cùng transaction.
   * - Thiếu → 'partial' + QR mới đúng phần còn thiếu (cùng mã, khách quét bù).
   * - Đủ hoặc dư → 'paid'; dư → sổ tiền thừa 'open' (mở lại nếu khách chuyển thêm sau khi thợ đã xử lý).
   */
  async function reconcile(s: Store, r: TransferRequest): Promise<TransferRequest> {
    const txs = (await s.bankTransactions.listByRequest(r.id)).filter((t) => t.match === 'matched');
    const res = await python.paymentsReconcile({ requested_vnd: r.amountVnd, received_vnd: txs.map((t) => t.amountVnd) });
    const next: TransferRequestStatus = res.status === 'unpaid' ? 'pending' : res.status === 'partial' ? 'partial' : 'paid';
    if (next !== r.status) assertTransition(TRANSFER_TRANSITIONS, r.status, next);
    const qrAmountVnd = next === 'paid' ? r.qrAmountVnd : res.remaining_vnd;
    let overpayment: Overpayment | undefined = r.overpayment;
    if (res.over_vnd > 0 && overpayment?.amountVnd !== res.over_vnd) overpayment = { status: 'open', amountVnd: res.over_vnd };
    const now = new Date().toISOString();
    const firstPaid = next === 'paid' && r.status !== 'paid';
    if (firstPaid && r.milestoneId) {
      const m = await s.milestones.get(r.milestoneId);
      if (!m || (r.projectId && m.projectId !== r.projectId)) {
        throw new AppError('CONFLICT', 'Không tìm thấy đợt thu tương ứng của dự án');
      }
      if (m.status === 'due' || m.status === 'overdue') {
        assertTransition(MILESTONE_TRANSITIONS, m.status, 'confirmed');
        const hasCash = txs.some((t) => t.provider === 'cash');
        const hasTransfer = txs.some((t) => t.provider !== 'cash');
        await s.milestones.update(m.id, {
          status: 'confirmed',
          paidAt: now,
          confirmedAt: now,
          paidNote: hasCash
            ? `${hasTransfer ? 'Tiền mặt và chuyển khoản' : 'Tiền mặt'} ${r.code}`
            : `Chuyển khoản ${r.code} (SePay)`,
        });
      }
    }
    return s.transferRequests.update(r.id, {
      status: next,
      receivedVnd: res.received_vnd,
      remainingVnd: res.remaining_vnd,
      overVnd: res.over_vnd,
      ...(overpayment ? { overpayment } : {}),
      ...(qrAmountVnd !== r.qrAmountVnd ? { qrAmountVnd, qrPayload: qrFor(r, qrAmountVnd) } : {}),
      updatedAt: now,
      ...(firstPaid ? { paidAt: now } : {}),
    });
  }

  /**
   * Xử lý 1 giao dịch ngân hàng (webhook thật hay giả lập đi chung đường này):
   * ghi 1 lần theo (provider, id) → tiền ra / tài khoản lạ: bỏ qua → tìm mã → khớp yêu cầu → đối soát.
   */
  async function ingest(input: IncomingTx): Promise<WebhookResult> {
    const out = await store.transaction(async (s): Promise<WebhookResult> => {
      const code = input.code?.toUpperCase() ?? findPaymentCode(input.content, prefix);
      const ignored =
        input.direction === 'out' ? 'Tiền ra' : !accounts.isKnown(input.accountNumber) ? 'Không phải tài khoản nhận tiền đang theo dõi' : undefined;
      // Idempotency: UNIQUE (provider, provider_tx_id) → webhook retry không cộng tiền 2 lần.
      const { tx, created } = await s.bankTransactions.insertIfNew({
        ...input,
        ...(code ? { code } : {}),
        match: ignored ? 'ignored' : 'unmatched',
        ...(ignored ? { note: ignored } : {}),
      });
      if (!created) return { duplicate: true, tx };
      if (ignored) return { duplicate: false, tx };
      const req = code ? await s.transferRequests.findByCode(code) : undefined;
      if (!req || req.status === 'cancelled') {
        const note = !code ? 'Không tìm thấy mã thanh toán trong nội dung' : !req ? `Mã ${code} không có yêu cầu nào` : `Yêu cầu ${code} đã huỷ`;
        return { duplicate: false, tx: await s.bankTransactions.update(tx.id, { note }) };
      }
      // UPDATE trước để khoá dòng yêu cầu (Postgres): 2 webhook cùng lúc cho 1 mã sẽ đối soát lần lượt, không lệch tổng.
      const locked = await s.transferRequests.update(req.id, { updatedAt: new Date().toISOString() });
      const matched = await s.bankTransactions.update(tx.id, { match: 'matched', requestId: req.id });
      return { duplicate: false, tx: matched, request: await reconcile(s, locked) };
    });
    if (!out.duplicate) await notifyTransaction(out.tx, out.request);
    return out;
  }

  return {
    ingest,
    events,
    notifyRequest,

    config(user: AuthUser) {
      return {
        account: accounts.forContractor(user.uid) ?? null,
        codePrefix: prefix,
        webhook: {
          auth: config.SEPAY_WEBHOOK_AUTH,
          configured: Boolean(config.SEPAY_WEBHOOK_AUTH === 'apikey' ? config.SEPAY_WEBHOOK_API_KEY : config.SEPAY_WEBHOOK_SECRET),
          path: '/v1/webhooks/sepay',
        },
      };
    },

    /** Kênh SSE của 1 thợ: yêu cầu của họ + tiền vào tài khoản nhận của họ. */
    channels(user: AuthUser): string[] {
      const a = accounts.forContractor(user.uid);
      return [`user:${user.uid}`, ...(a ? [`account:${a.accountNo}`] : [])];
    },

    async create(user: AuthUser, body: z.infer<typeof CreateTransferBody>): Promise<TransferRequest> {
      const r = await createRequest(store, { ...body, createdBy: user.uid });
      notifyRequest(r);
      return r;
    },

    /** G4 [2]: kiểm tra cấu hình trước khi ghi phát sinh, kể cả trên store không rollback. */
    requireAccountFor(uid: string) {
      return requireAccount(accounts, uid);
    },

    /** G4 [2]: tạo yêu cầu trong transaction Xuất phát sinh. */
    createForMilestone(s: Store, input: Required<RequestInput>) {
      return createRequest(s, input);
    },

    async list(user: AuthUser) {
      return (await store.transferRequests.listByCreator(user.uid)).sort((a, b) => b.createdAt.localeCompare(a.createdAt));
    },

    async get(user: AuthUser, id: string) {
      const { request, transactions } = await requestWithTransactions(user, id);
      if (request.createdBy === user.uid) return { request, transactions };
      // Ẩn payload ngân hàng và dữ liệu nội bộ của thợ. Ảnh chứng từ được trả qua danh sách phát sinh.
      return { request, transactions: transactions.filter((t) => t.match === 'matched').map(({ raw, note, proof, ...tx }) => tx) };
    },

    /** G4 [3]: dựng QR theo số tiền chọn, giữ nguyên mã và QR mặc định đã lưu. */
    async qrSvg(user: AuthUser, id: string, amount?: number): Promise<string> {
      const r = await readable(user, id);
      let payload = r.qrPayload;
      if (amount !== undefined) {
        if (r.status === 'paid' || r.status === 'cancelled') {
          throw new AppError('VALIDATION_ERROR', 'Yêu cầu đã thanh toán đủ hoặc đã huỷ');
        }
        if (!r.projectId) throw new AppError('VALIDATION_ERROR', 'Chỉ chọn số tiền cho QR thanh toán phát sinh');
        if (amount > r.remainingVnd) throw new AppError('VALIDATION_ERROR', 'Số tiền vượt quá số còn thiếu');
        payload = qrFor(r, amount);
      }
      return QRCode.toString(payload, { type: 'svg', errorCorrectionLevel: 'M', margin: 2 });
    },

    async cancel(user: AuthUser, id: string) {
      const r = await owned(user, id);
      if (r.milestoneId) throw new AppError('CONFLICT', 'Không thể huỷ yêu cầu gắn với đợt thu. Hãy lập phát sinh giảm để điều chỉnh');
      assertTransition(TRANSFER_TRANSITIONS, r.status, 'cancelled');
      const now = new Date().toISOString();
      const out = await store.transferRequests.update(id, { status: 'cancelled', cancelledAt: now, updatedAt: now });
      notifyRequest(out);
      return out;
    },

    /** Sổ tiền thừa: thợ ghi đã hoàn cho khách hoặc trừ vào lần thanh toán sau. */
    async resolveOverpayment(user: AuthUser, id: string, body: z.infer<typeof OverpaymentBody>) {
      const r = await owned(user, id);
      if (!r.overpayment || r.overVnd <= 0) throw new AppError('CONFLICT', 'Yêu cầu này không có tiền thừa');
      if (r.overpayment.status !== 'open') throw new AppError('CONFLICT', 'Tiền thừa đã được xử lý');
      const out = await store.transferRequests.update(id, {
        overpayment: {
          status: body.action,
          amountVnd: r.overVnd,
          ...(body.note ? { note: body.note } : {}),
          resolvedAt: new Date().toISOString(),
          resolvedBy: user.uid,
        },
        updatedAt: new Date().toISOString(),
      });
      notifyRequest(out);
      return out;
    },

    /** Tiền vào chưa khớp yêu cầu nào (sai mã, khách gõ thiếu) → thợ gán tay. */
    async unmatched(user: AuthUser) {
      const a = accounts.forContractor(user.uid);
      if (!a) return [];
      return (await store.bankTransactions.listByMatch('unmatched'))
        .filter((t) => t.accountNumber === a.accountNo)
        .sort((x, y) => y.transactionAt.localeCompare(x.transactionAt));
    },

    async assign(user: AuthUser, txId: string, requestId: string) {
      const req = await owned(user, requestId);
      if (req.status === 'cancelled') throw new AppError('CONFLICT', 'Yêu cầu đã huỷ');
      const out = await store.transaction(async (s) => {
        const tx = await s.bankTransactions.get(txId);
        if (!tx || tx.accountNumber !== req.bank.accountNo) throw new AppError('NOT_FOUND', 'Không tìm thấy giao dịch');
        if (tx.match !== 'unmatched') throw new AppError('CONFLICT', 'Giao dịch đã được xử lý');
        const locked = await s.transferRequests.update(req.id, { updatedAt: new Date().toISOString() });
        const matched = await s.bankTransactions.update(tx.id, { match: 'matched', requestId: req.id, note: `Thợ gán tay vào ${req.code}` });
        return { tx: matched, request: await reconcile(s, locked) };
      });
      await notifyTransaction(out.tx, out.request);
      return out.request;
    },

    /** G4 [2], [1]: thợ ghi tiền mặt kèm ghi chú hoặc ảnh và địa điểm nếu có. */
    async recordCash(user: AuthUser, id: string, body: z.infer<typeof CashBody>) {
      const req = await owned(user, id);
      if (!req.projectId) throw new AppError('CONFLICT', 'Chỉ ghi tiền mặt cho yêu cầu thanh toán phát sinh');
      const note = body.note || undefined;
      if (!note && !body.photoIds.length) throw new AppError('VALIDATION_ERROR', 'Cần ghi chú hoặc ảnh');
      // Kiểm tra trước khi ghi vì store RAM và file không rollback.
      cashAmount(req, body);
      const photoIds = await photosService(deps).attach(req.projectId, body.photoIds, ['payment']);
      const { request, tx } = await store.transaction(async (s) => {
        // Khoá như ingest, đọc lại phần còn thiếu nếu có giao dịch khác vừa khớp.
        const locked = await s.transferRequests.update(id, { updatedAt: new Date().toISOString() });
        const amountVnd = cashAmount(locked, body);
        const { tx, created } = await s.bankTransactions.insertIfNew({
          provider: 'cash', providerTxId: randomUUID(), gateway: 'Tiền mặt', accountNumber: locked.bank.accountNo,
          direction: 'in', match: 'matched', requestId: locked.id, amountVnd, content: note ?? 'Tiền mặt',
          transactionAt: new Date().toISOString(),
          proof: { photoIds, note, recordedBy: user.uid, ...(body.location ? { location: toPlace(body.location) } : {}) },
          raw: { cash: true },
        });
        if (!created) throw new AppError('CONFLICT', 'Trùng mã giao dịch tiền mặt');
        return { tx, request: await reconcile(s, locked) };
      });
      await notifyTransaction(tx, request);
      return request;
    },

    /**
     * G4 [2], [1]: biên nhận khi đã nhận đủ, kèm hình thức thanh toán và địa chỉ nhận tiền mặt nếu có.
     * Mã SHA-256 tính trên nội dung biên nhận (không gồm giờ in) để đối chiếu bản in với dữ liệu gốc.
     */
    async receipt(user: AuthUser, id: string): Promise<{ pdf: Buffer; filename: string }> {
      const { request: r, transactions } = await requestWithTransactions(user, id);
      if (r.status !== 'paid') throw new AppError('CONFLICT', 'Chỉ lập biên nhận khi đã nhận đủ tiền');
      const t = await store.contractors.get(r.createdBy);
      const data = {
        code: r.code,
        description: r.description,
        requestedVnd: r.amountVnd,
        receivedVnd: r.receivedVnd,
        remainingVnd: r.remainingVnd,
        overVnd: r.overVnd,
        overStatus: r.overpayment?.status,
        overNote: r.overpayment?.note,
        paidAt: r.paidAt,
        payeeName: r.bank.accountName,
        bankName: r.bank.bankName ?? `BIN ${r.bank.bin}`,
        accountNo: r.bank.accountNo,
        contractor: t
          ? {
              name: t.companyName ?? t.displayName,
              phone: t.phoneE164,
              email: t.emailLower,
              taxCode: t.taxCode,
              logoUrl: t.logo ? deps.files.originalUrl(t.logo, 600).url : undefined,
            }
          : undefined,
        transactions: transactions
          .filter((x) => x.match === 'matched')
          .map((x) => ({
            method: x.provider === 'cash' ? 'cash' : 'transfer',
            ...(x.provider === 'cash' && x.proof?.location ? { locationText: x.proof.location.addressText } : {}),
            transactionAt: x.transactionAt,
            gateway: x.gateway,
            provider: x.provider,
            providerTxId: x.providerTxId,
            referenceCode: x.referenceCode,
            content: x.content,
            amountVnd: x.amountVnd,
          })),
      };
      const { logoUrl: _logo, ...contractorForHash } = data.contractor ?? {};
      const fingerprint = sha256({ ...data, contractor: data.contractor ? contractorForHash : undefined });
      const pdf = await python.renderDocument('receipt', snakeize({ ...data, issuedAt: new Date().toISOString(), fingerprint }));
      return { pdf, filename: `bien-nhan-${r.code}.pdf` };
    },

    /** Dev/test: giả 1 giao dịch ngân hàng, đi đúng đường của webhook thật (không cần tiền thật). */
    async simulate(user: AuthUser, body: z.infer<typeof SimulateBody>) {
      const a = requireAccount(accounts, user.uid);
      return ingest({
        provider: 'simulator',
        providerTxId: body.providerTxId ?? randomUUID(),
        gateway: 'Giả lập',
        accountNumber: body.accountNumber ?? a.accountNo,
        direction: body.direction,
        amountVnd: body.amountVnd,
        content: body.content,
        referenceCode: `SIM${Date.now()}`,
        transactionAt: new Date().toISOString(),
        raw: { simulated: true, ...body },
      });
    },
  };
}
