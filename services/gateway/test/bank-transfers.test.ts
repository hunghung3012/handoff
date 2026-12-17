import { createHmac } from 'node:crypto';
import { describe, expect, it } from 'vitest';
import { findPaymentCode, generatePaymentCode } from '../src/modules/bank-transfers/payment-code.js';
import { verifySepay, vnTimeToIso } from '../src/modules/bank-transfers/sepay.js';
import { buildVietQr, crc16, parseTlv } from '../src/modules/bank-transfers/vietqr.js';
import { KHACH, THO, testApp } from './helpers.js';

const ENV = {
  VIETQR_BANK_BIN: '970422',
  VIETQR_ACCOUNT_NO: '0123456789',
  VIETQR_ACCOUNT_NAME: 'Nguyen Van Tho',
  VIETQR_BANK_NAME: 'MB Bank',
  SEPAY_WEBHOOK_API_KEY: 'khoa-test',
};
const APIKEY = { authorization: 'Apikey khoa-test' };

let seq = 1000;
/** Payload SePay mẫu (https://developer.sepay.vn/en/sepay-webhooks/tich-hop-webhook). */
const sepay = (content: string, transferAmount: number, extra: object = {}) => ({
  id: ++seq,
  gateway: 'MBBank',
  transactionDate: '2026-12-17 09:15:30',
  accountNumber: '0123456789',
  subAccount: '',
  code: null,
  content,
  transferType: 'in',
  description: `NGUYEN VAN A ${content}`,
  transferAmount,
  accumulated: 0,
  referenceCode: `FT${seq}`,
  ...extra,
});

describe('G4: VietQR', () => {
  it('CRC-16/CCITT-FALSE đúng chuẩn ("123456789" → 29B1)', () => {
    expect(crc16('123456789')).toBe('29B1');
  });

  it('chuỗi QR có BIN, STK, số tiền, nội dung và CRC tự kiểm được', () => {
    const qr = buildVietQr({ bin: '970422', accountNo: '0123456789', amountVnd: 1500000, content: 'HD7K2Q9X' });
    const f = parseTlv(qr);
    expect(f['00']).toBe('01');
    expect(f['01']).toBe('12');
    const m = parseTlv(f['38']!);
    expect(m['00']).toBe('A000000727');
    expect(parseTlv(m['01']!)).toEqual({ '00': '970422', '01': '0123456789' });
    expect(m['02']).toBe('QRIBFTTA');
    expect(f['53']).toBe('704');
    expect(f['54']).toBe('1500000');
    expect(f['58']).toBe('VN');
    expect(parseTlv(f['62']!)['08']).toBe('HD7K2Q9X');
    expect(qr.slice(-4)).toBe(crc16(qr.slice(0, -4)));
  });

  it('từ chối dữ liệu sai', () => {
    expect(() => buildVietQr({ bin: '97042', accountNo: '1', amountVnd: 1, content: 'x' })).toThrow();
    expect(() => buildVietQr({ bin: '970422', accountNo: '1', amountVnd: 1.5, content: 'x' })).toThrow();
    expect(() => buildVietQr({ bin: '970422', accountNo: '1', amountVnd: 1, content: 'có dấu' })).toThrow();
  });
});

describe('G4: mã thanh toán', () => {
  it('sinh đúng mẫu, tìm được trong nội dung ngân hàng đã đổi chữ', () => {
    const code = generatePaymentCode('HD');
    expect(code).toMatch(/^HD[2-9A-HJ-KM-NP-Z]{6}$/);
    expect(findPaymentCode(`MBVCB.123.${code.toLowerCase()} thanh toan`, 'HD')).toBe(code);
    expect(findPaymentCode('chuyen tien sua nha', 'HD')).toBeUndefined();
    // Dính thêm chữ phía sau → không phải mã.
    expect(findPaymentCode(`${code}X`, 'HD')).toBeUndefined();
  });
});

describe('G4: xác thực webhook SePay', () => {
  const cfg = { SEPAY_WEBHOOK_AUTH: 'hmac' as const, SEPAY_WEBHOOK_API_KEY: '', SEPAY_WEBHOOK_SECRET: 'bi-mat' };
  const body = '{"id":1}';
  const sign = (ts: number, b = body) => `sha256=${createHmac('sha256', 'bi-mat').update(`${ts}.${b}`).digest('hex')}`;

  it('HMAC đúng thì qua; sai chữ ký, sửa body, quá 5 phút thì chặn', () => {
    const now = 1_800_000_000;
    expect(() => verifySepay(cfg, { 'x-sepay-signature': sign(now), 'x-sepay-timestamp': String(now) }, body, now)).not.toThrow();
    expect(() => verifySepay(cfg, { 'x-sepay-signature': sign(now), 'x-sepay-timestamp': String(now) }, '{"id":2}', now)).toThrow();
    expect(() => verifySepay(cfg, { 'x-sepay-signature': sign(now - 301), 'x-sepay-timestamp': String(now - 301) }, body, now)).toThrow();
    expect(() => verifySepay(cfg, {}, body, now)).toThrow();
  });

  it('giờ SePay (giờ VN) đổi sang UTC', () => {
    expect(vnTimeToIso('2026-12-17 09:15:30')).toBe('2026-12-17T02:15:30.000Z');
  });
});

describe('G4: yêu cầu chuyển khoản + đối soát tự động', () => {
  it('thiếu cấu hình tài khoản → không tạo được', async () => {
    const app = await testApp();
    const r = await app.inject({ method: 'POST', url: '/v1/bank-transfers', headers: THO, payload: { amountVnd: 1000, description: 'x' } });
    expect(r.statusCode).toBe(409);
  });

  it('khớp mã + đủ tiền → tự xác nhận; chuyển 2 lần; webhook gửi lại không cộng trùng', async () => {
    const app = await testApp({ env: ENV });
    const created = await app.inject({ method: 'POST', url: '/v1/bank-transfers', headers: THO, payload: { amountVnd: 1500000, description: 'Đợt 2: sơn phòng khách' } });
    expect(created.statusCode).toBe(201);
    const req = created.json();
    expect(req).toMatchObject({ status: 'pending', amountVnd: 1500000, remainingVnd: 1500000, bank: { bin: '970422', accountName: 'NGUYEN VAN THO' } });
    expect(parseTlv(req.qrPayload)['54']).toBe('1500000');
    expect((await app.inject({ url: `/v1/bank-transfers/${req.id}/qr.svg`, headers: THO })).body).toContain('<svg');

    // Khách / người khác không xem được.
    expect((await app.inject({ url: `/v1/bank-transfers/${req.id}`, headers: KHACH })).statusCode).toBe(403);
    expect((await app.inject({ url: `/v1/bank-transfers/${req.id}`, headers: { 'x-dev-user': 'tho2:contractor' } })).statusCode).toBe(404);

    const hook = (payload: object, headers: Record<string, string> = APIKEY) =>
      app.inject({ method: 'POST', url: '/v1/webhooks/sepay', headers: { ...headers, 'content-type': 'application/json' }, payload: JSON.stringify(payload) });

    // Sai key → 401, không ghi gì.
    expect((await hook(sepay(req.code, 1500000), { authorization: 'Apikey sai' })).statusCode).toBe(401);

    const first = sepay(`${req.code} chuyen tien dot 2`, 1000000);
    const r1 = await hook(first);
    expect(r1.statusCode).toBe(200);
    expect(r1.json()).toEqual({ success: true });
    let d = (await app.inject({ url: `/v1/bank-transfers/${req.id}`, headers: THO })).json();
    expect(d.request).toMatchObject({ status: 'partial', receivedVnd: 1000000, remainingVnd: 500000, qrAmountVnd: 500000 });
    // Chuyển thiếu → QR mới chỉ đúng phần còn thiếu, cùng mã.
    expect(parseTlv(d.request.qrPayload)['54']).toBe('500000');
    expect(parseTlv(parseTlv(d.request.qrPayload)['62']!)['08']).toBe(req.code);

    // SePay gửi lại đúng giao dịch đó → vẫn 200, không cộng thêm.
    expect((await hook(first)).json()).toEqual({ success: true });
    d = (await app.inject({ url: `/v1/bank-transfers/${req.id}`, headers: THO })).json();
    expect(d.request.receivedVnd).toBe(1000000);
    expect(d.transactions).toHaveLength(1);

    await hook(sepay(req.code.toLowerCase(), 500000));
    d = (await app.inject({ url: `/v1/bank-transfers/${req.id}`, headers: THO })).json();
    expect(d.request).toMatchObject({ status: 'paid', receivedVnd: 1500000, remainingVnd: 0 });
    expect(d.request.paidAt).toBeTruthy();
    expect(d.transactions.map((t: { transactionAt: string }) => t.transactionAt)).toEqual(['2026-12-17T02:15:30.000Z', '2026-12-17T02:15:30.000Z']);

    // Paid rồi không huỷ được.
    expect((await app.inject({ method: 'POST', url: `/v1/bank-transfers/${req.id}/cancel`, headers: THO })).statusCode).toBe(409);

    // Biên nhận PDF từ dữ liệu SePay (gateway gửi estimator; fakePython trả lại JSON để kiểm).
    const pdf = await app.inject({ url: `/v1/bank-transfers/${req.id}/receipt.pdf`, headers: THO });
    expect(pdf.statusCode).toBe(200);
    expect(pdf.headers['content-disposition']).toContain(`bien-nhan-${req.code}.pdf`);
    const sent = JSON.parse(pdf.body.replace('%PDF-fake receipt ', ''));
    expect(sent).toMatchObject({ code: req.code, requested_vnd: 1500000, received_vnd: 1500000, remaining_vnd: 0, over_vnd: 0, account_no: '0123456789' });
    expect(sent.transactions[0]).toMatchObject({ provider: 'sepay', provider_tx_id: String(first.id), reference_code: first.referenceCode, amount_vnd: 1000000 });
    expect(sent.fingerprint).toMatch(/^[0-9a-f]{64}$/);
  });

  it('chưa đủ tiền → chưa lập biên nhận', async () => {
    const app = await testApp({ env: ENV });
    const req = (await app.inject({ method: 'POST', url: '/v1/bank-transfers', headers: THO, payload: { amountVnd: 2000, description: 'x' } })).json();
    expect((await app.inject({ url: `/v1/bank-transfers/${req.id}/receipt.pdf`, headers: THO })).statusCode).toBe(409);
  });

  it('sai mã → vào hàng chờ, thợ gán tay; tiền ra / tài khoản khác → bỏ qua; chuyển dư → vẫn paid + sổ tiền thừa', async () => {
    const app = await testApp({ env: ENV });
    const req = (await app.inject({ method: 'POST', url: '/v1/bank-transfers', headers: THO, payload: { amountVnd: 2000, description: 'thử' } })).json();
    const sim = (payload: object) => app.inject({ method: 'POST', url: '/v1/dev/bank-transfers/simulate', headers: THO, payload });

    const wrong = (await sim({ content: 'chuyen tien sua nha', amountVnd: 1500 })).json();
    expect(wrong.tx).toMatchObject({ match: 'unmatched', note: 'Không tìm thấy mã thanh toán trong nội dung' });
    expect((await sim({ content: req.code, amountVnd: 2000, direction: 'out' })).json().tx.match).toBe('ignored');
    expect((await sim({ content: req.code, amountVnd: 2000, accountNumber: '999' })).json().tx.match).toBe('ignored');

    const un = (await app.inject({ url: '/v1/bank-transfers/unmatched', headers: THO })).json().items;
    expect(un.map((t: { id: string }) => t.id)).toEqual([wrong.tx.id]);

    const assigned = await app.inject({ method: 'POST', url: `/v1/bank-transactions/${wrong.tx.id}/assign`, headers: THO, payload: { requestId: req.id } });
    expect(assigned.json()).toMatchObject({ status: 'partial', receivedVnd: 1500, remainingVnd: 500 });
    expect((await app.inject({ method: 'POST', url: `/v1/bank-transactions/${wrong.tx.id}/assign`, headers: THO, payload: { requestId: req.id } })).statusCode).toBe(409);

    const over = (await sim({ content: req.code, amountVnd: 1000 })).json();
    expect(over.request).toMatchObject({ status: 'paid', receivedVnd: 2500, overVnd: 500, overpayment: { status: 'open', amountVnd: 500 } });

    const resolve = (payload: object) => app.inject({ method: 'POST', url: `/v1/bank-transfers/${req.id}/overpayment`, headers: THO, payload });
    expect((await resolve({ action: 'refunded', note: 'Đã hoàn tiền mặt' })).json().overpayment).toMatchObject({ status: 'refunded', amountVnd: 500, note: 'Đã hoàn tiền mặt', resolvedBy: 'tho1' });
    expect((await resolve({ action: 'credited' })).statusCode).toBe(409);

    // Khách chuyển thêm sau khi thợ đã xử lý → sổ tiền thừa mở lại với số mới.
    const more = (await sim({ content: req.code, amountVnd: 300 })).json();
    expect(more.request).toMatchObject({ status: 'paid', overVnd: 800, overpayment: { status: 'open', amountVnd: 800 } });
  });

  it('SSE: thợ nhận sự kiện khi tiền vào, không cần hỏi lại', async () => {
    const app = await testApp({ env: ENV });
    await app.listen({ port: 0, host: '127.0.0.1' });
    try {
      const base = `http://127.0.0.1:${(app.server.address() as { port: number }).port}`;
      const req = (await app.inject({ method: 'POST', url: '/v1/bank-transfers', headers: THO, payload: { amountVnd: 2000, description: 'sse' } })).json();
      const ctl = new AbortController();
      const res = await fetch(`${base}/v1/bank-transfers/events`, { headers: THO, signal: ctl.signal });
      expect(res.headers.get('content-type')).toContain('text/event-stream');
      const reader = res.body!.pipeThrough(new TextDecoderStream()).getReader();
      let buf = '';
      const until = async (s: string) => {
        while (!buf.includes(s)) buf += (await reader.read()).value ?? '';
      };
      await until('event: ready');
      await app.inject({ method: 'POST', url: '/v1/dev/bank-transfers/simulate', headers: THO, payload: { content: req.code, amountVnd: 2000 } });
      await until('"status":"paid"');
      expect(buf).toContain(`"requestId":"${req.id}"`);
      expect(buf).toContain('"type":"transaction"');
      ctl.abort();
    } finally {
      await app.close();
    }
  });

  it('huỷ yêu cầu → tiền chuyển sau đó không khớp', async () => {
    const app = await testApp({ env: ENV });
    const req = (await app.inject({ method: 'POST', url: '/v1/bank-transfers', headers: THO, payload: { amountVnd: 5000, description: 'huỷ' } })).json();
    expect((await app.inject({ method: 'POST', url: `/v1/bank-transfers/${req.id}/cancel`, headers: THO })).json().status).toBe('cancelled');
    const r = (await app.inject({ method: 'POST', url: '/v1/dev/bank-transfers/simulate', headers: THO, payload: { content: req.code, amountVnd: 5000 } })).json();
    expect(r.tx).toMatchObject({ match: 'unmatched', note: `Yêu cầu ${req.code} đã huỷ` });
  });

  it('production (đăng nhập ảo tắt): không có giả lập và trang test', async () => {
    const app = await testApp({ env: { ...ENV, AUTH_MODE: 'firebase', ALLOW_DEV_LOGIN: 'false' } });
    expect((await app.inject({ url: '/dev/bank-transfers' })).statusCode).toBe(404);
    expect((await app.inject({ method: 'POST', url: '/v1/dev/bank-transfers/simulate', payload: {} })).statusCode).toBe(404);
    // Webhook vẫn chạy (Authorization là Apikey, không phải token Firebase).
    const r = await app.inject({
      method: 'POST', url: '/v1/webhooks/sepay', headers: { ...APIKEY, 'content-type': 'application/json' },
      payload: JSON.stringify(sepay('khong ma', 1000)),
    });
    expect(r.json()).toEqual({ success: true });
  });

  it('trang test mở được ở dev', async () => {
    const app = await testApp({ env: ENV });
    const r = await app.inject({ url: '/dev/bank-transfers' });
    expect(r.statusCode).toBe(200);
    expect(r.body).toContain('Thử chuyển khoản VietQR');
  });
});
