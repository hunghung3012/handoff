import { createHmac, timingSafeEqual } from 'node:crypto';
import { z } from 'zod';
import type { Config } from '../../config.js';
import { AppError } from '../../shared/errors.js';
import type { IncomingTx } from './bank-feed.js';

/**
 * G4: adapter webhook SePay (https://developer.sepay.vn/en/sepay-webhooks/tich-hop-webhook).
 * SePay đọc biến động số dư tài khoản đã liên kết rồi POST JSON về đây. Thành công = HTTP 200 + {"success": true}.
 */
export const SepayPayload = z.object({
  id: z.number().int(),
  gateway: z.string(),
  /** "YYYY-MM-DD HH:mm:ss", giờ Việt Nam. */
  transactionDate: z.string().regex(/^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$/),
  accountNumber: z.string(),
  subAccount: z.string().nullish(),
  code: z.string().nullish(),
  content: z.string(),
  transferType: z.enum(['in', 'out']),
  description: z.string().nullish(),
  transferAmount: z.number().int().positive(),
  accumulated: z.number().nullish(),
  referenceCode: z.string().nullish(),
});
export type SepayPayload = z.infer<typeof SepayPayload>;

/** Chống phát lại webhook HMAC cũ: lệch quá 5 phút thì từ chối (như mẫu của SePay). */
const MAX_SKEW_S = 300;

function safeEqual(a: string, b: string) {
  const x = Buffer.from(a);
  const y = Buffer.from(b);
  return x.length === y.length && timingSafeEqual(x, y);
}

/** Kiểm webhook đúng là SePay gửi. Sai → UNAUTHORIZED (SePay ghi log lỗi, mình xem trên my.sepay.vn). */
export function verifySepay(
  config: Pick<Config, 'SEPAY_WEBHOOK_AUTH' | 'SEPAY_WEBHOOK_API_KEY' | 'SEPAY_WEBHOOK_SECRET'>,
  headers: Record<string, string | string[] | undefined>,
  rawBody: string,
  nowS = Math.floor(Date.now() / 1000),
): void {
  const h = (k: string) => {
    const v = headers[k];
    return Array.isArray(v) ? v[0] : v;
  };
  if (config.SEPAY_WEBHOOK_AUTH === 'apikey') {
    if (!config.SEPAY_WEBHOOK_API_KEY) throw new AppError('UNAUTHORIZED', 'Chưa cấu hình SEPAY_WEBHOOK_API_KEY');
    const auth = h('authorization') ?? '';
    if (!auth.startsWith('Apikey ') || !safeEqual(auth.slice('Apikey '.length), config.SEPAY_WEBHOOK_API_KEY)) {
      throw new AppError('UNAUTHORIZED', 'Sai API Key webhook');
    }
    return;
  }
  if (!config.SEPAY_WEBHOOK_SECRET) throw new AppError('UNAUTHORIZED', 'Chưa cấu hình SEPAY_WEBHOOK_SECRET');
  const sig = h('x-sepay-signature') ?? '';
  const ts = Number(h('x-sepay-timestamp'));
  if (!Number.isInteger(ts) || Math.abs(nowS - ts) > MAX_SKEW_S) throw new AppError('UNAUTHORIZED', 'Webhook hết hạn hoặc thiếu timestamp');
  const want = `sha256=${createHmac('sha256', config.SEPAY_WEBHOOK_SECRET).update(`${ts}.${rawBody}`).digest('hex')}`;
  if (!safeEqual(sig, want)) throw new AppError('UNAUTHORIZED', 'Sai chữ ký HMAC webhook');
}

/** "2024-07-02 11:08:33" (giờ VN) → ISO UTC. */
export function vnTimeToIso(s: string): string {
  return new Date(`${s.replace(' ', 'T')}+07:00`).toISOString();
}

export function fromSepay(p: SepayPayload): IncomingTx {
  return {
    provider: 'sepay',
    providerTxId: String(p.id),
    gateway: p.gateway,
    accountNumber: p.accountNumber,
    direction: p.transferType,
    amountVnd: p.transferAmount,
    content: p.content,
    ...(p.referenceCode ? { referenceCode: p.referenceCode } : {}),
    transactionAt: vnTimeToIso(p.transactionDate),
    ...(p.code ? { code: p.code } : {}),
    raw: p,
  };
}
