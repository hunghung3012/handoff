import { randomUUID } from 'node:crypto';
import QRCode from 'qrcode';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import type { AuthUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { assertTransition, type Transitions } from '../../shared/state-machine.js';
import type { Store } from '../../store/store.js';
import type { BankTransaction, TransferRequest, TransferRequestStatus } from '../../store/types.js';
import { envBankAccounts, requireAccount, type BankAccountSource, type IncomingTx } from './bank-feed.js';
import { findPaymentCode, generatePaymentCode } from './payment-code.js';
import { buildVietQr } from './vietqr.js';

/** docs/01-requirements/state-machines.md#yêu-cầu-chuyển-khoản-transfer_request */
export const TRANSFER_TRANSITIONS: Transitions<TransferRequestStatus> = {
  pending: ['partial', 'paid', 'overpaid', 'cancelled'],
  partial: ['paid', 'overpaid'],
  paid: ['overpaid'],
};

export const CreateTransferBody = z.object({
  amountVnd: z.number().int().positive().max(100_000_000_000),
  description: z.string().trim().min(1).max(200),
});

export const SimulateBody = z.object({
  /** Nội dung chuyển khoản như khách gõ; mặc định = mã của yêu cầu. */
  content: z.string().max(200),
  amountVnd: z.number().int().positive(),
  /** Gửi lại cùng id để thử chống trùng. Trống → id mới. */
  providerTxId: z.string().min(1).max(64).optional(),
  direction: z.enum(['in', 'out']).default('in'),
  /** Trống → tài khoản nhận đang cấu hình. */
  accountNumber: z.string().optional(),
});

export const AssignBody = z.object({ requestId: z.string().min(1) });

export type WebhookResult = { duplicate: boolean; tx: BankTransaction; request?: TransferRequest };

/** G4: yêu cầu chuyển khoản VietQR + đối soát tự động từ webhook ngân hàng. Chưa gắn đợt thanh toán (G1). */
export function bankTransfersService(deps: Deps, accounts: BankAccountSource = envBankAccounts(deps.config)) {
  const { store, python, config } = deps;
  const prefix = config.PAYMENT_CODE_PREFIX;

  async function owned(user: AuthUser, id: string): Promise<TransferRequest> {
    const r = await store.transferRequests.get(id);
    if (!r || r.createdBy !== user.uid) throw new AppError('NOT_FOUND', 'Không tìm thấy yêu cầu chuyển khoản');
    return r;
  }

  /** Tính lại đã nhận / còn thiếu / thừa từ các giao dịch đã khớp (estimator: luật 1, tiền chỉ tính ở estimator). */
  async function reconcile(s: Store, r: TransferRequest): Promise<TransferRequest> {
    const txs = (await s.bankTransactions.listByRequest(r.id)).filter((t) => t.match === 'matched');
    const res = await python.paymentsReconcile({ requested_vnd: r.amountVnd, received_vnd: txs.map((t) => t.amountVnd) });
    const next: TransferRequestStatus = res.status === 'unpaid' ? 'pending' : res.status;
    if (next !== r.status) assertTransition(TRANSFER_TRANSITIONS, r.status, next);
    const now = new Date().toISOString();
    return s.transferRequests.update(r.id, {
      status: next,
      receivedVnd: res.received_vnd,
      remainingVnd: res.remaining_vnd,
      overVnd: res.over_vnd,
      updatedAt: now,
      ...(next !== r.status && (next === 'paid' || next === 'overpaid') && !r.paidAt ? { paidAt: now } : {}),
    });
  }

  /**
   * Xử lý 1 giao dịch ngân hàng (webhook thật hay giả lập đi chung đường này):
   * ghi 1 lần theo (provider, id) → tiền ra / tài khoản lạ: bỏ qua → tìm mã → khớp yêu cầu → đối soát.
   */
  async function ingest(input: IncomingTx): Promise<WebhookResult> {
    return store.transaction(async (s) => {
      const code = input.code?.toUpperCase() ?? findPaymentCode(input.content, prefix);
      const ignored =
        input.direction === 'out' ? 'Tiền ra' : !accounts.isKnown(input.accountNumber) ? 'Không phải tài khoản nhận tiền đang theo dõi' : undefined;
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
  }

  return {
    ingest,
    config(user: AuthUser) {
      const a = accounts.forContractor(user.uid);
      return {
        account: a ?? null,
        codePrefix: prefix,
        webhook: {
          auth: config.SEPAY_WEBHOOK_AUTH,
          configured: Boolean(config.SEPAY_WEBHOOK_AUTH === 'apikey' ? config.SEPAY_WEBHOOK_API_KEY : config.SEPAY_WEBHOOK_SECRET),
          path: '/v1/webhooks/sepay',
        },
      };
    },

    async create(user: AuthUser, body: z.infer<typeof CreateTransferBody>): Promise<TransferRequest> {
      const bank = requireAccount(accounts, user.uid);
      for (let attempt = 0; attempt < 5; attempt++) {
        const code = generatePaymentCode(prefix);
        if (await store.transferRequests.findByCode(code)) continue;
        return store.transferRequests.create({
          createdBy: user.uid,
          code,
          amountVnd: body.amountVnd,
          description: body.description,
          bank,
          qrPayload: buildVietQr({ bin: bank.bin, accountNo: bank.accountNo, amountVnd: body.amountVnd, content: code }),
          status: 'pending',
          receivedVnd: 0,
          remainingVnd: body.amountVnd,
          overVnd: 0,
        });
      }
      throw new AppError('CONFLICT', 'Không sinh được mã thanh toán mới, thử lại');
    },

    async list(user: AuthUser) {
      return (await store.transferRequests.listByCreator(user.uid)).sort((a, b) => b.createdAt.localeCompare(a.createdAt));
    },

    async get(user: AuthUser, id: string) {
      const request = await owned(user, id);
      const transactions = (await store.bankTransactions.listByRequest(id)).sort((a, b) => a.transactionAt.localeCompare(b.transactionAt));
      return { request, transactions };
    },

    async qrSvg(user: AuthUser, id: string): Promise<string> {
      const r = await owned(user, id);
      return QRCode.toString(r.qrPayload, { type: 'svg', errorCorrectionLevel: 'M', margin: 2 });
    },

    async cancel(user: AuthUser, id: string) {
      const r = await owned(user, id);
      assertTransition(TRANSFER_TRANSITIONS, r.status, 'cancelled');
      const now = new Date().toISOString();
      return store.transferRequests.update(id, { status: 'cancelled', cancelledAt: now, updatedAt: now });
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
      return store.transaction(async (s) => {
        const tx = await s.bankTransactions.get(txId);
        if (!tx || tx.accountNumber !== req.bank.accountNo) throw new AppError('NOT_FOUND', 'Không tìm thấy giao dịch');
        if (tx.match !== 'unmatched') throw new AppError('CONFLICT', 'Giao dịch đã được xử lý');
        const locked = await s.transferRequests.update(req.id, { updatedAt: new Date().toISOString() });
        await s.bankTransactions.update(tx.id, { match: 'matched', requestId: req.id, note: `Thợ gán tay vào ${req.code}` });
        return reconcile(s, locked);
      });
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
        transactionAt: new Date().toISOString(),
        raw: { simulated: true, ...body },
      });
    },
  };
}
