import QRCode from 'qrcode';
import { describe, expect, it, vi } from 'vitest';
import { parseTlv } from '../src/modules/bank-transfers/vietqr.js';
import { KHACH, THO, fakeJpeg, multipart, post, setupContract, testApp } from './helpers.js';

const env = {
  VIETQR_BANK_BIN: '970422',
  VIETQR_ACCOUNT_NO: '0123456789',
  VIETQR_ACCOUNT_NAME: 'Nguyen Van Tho',
  SEPAY_WEBHOOK_API_KEY: 'khoa-test',
};

/** G4 [4]: thợ lập và Xuất phát sinh, khách lấy mã chuyển khoản từ danh sách của dự án. */
async function setupExport() {
  const app = await testApp({ env });
  const { project } = await setupContract(app);
  const url = `/v1/projects/${project.id}/change-orders`;
  const draft = await post(app, url, THO, {
    kind: 'manual', title: 'Vận chuyển', reason: 'Chuyển gạch lên tầng 3', amountVnd: 1_500_000,
  });
  expect(draft.statusCode).toBe(201);
  expect(draft.json()).toMatchObject({ kind: 'manual', status: 'draft' });
  const exported = await post(app, `/v1/change-orders/${draft.json().id}/export`, THO);
  expect(exported.statusCode).toBe(200);
  const order = exported.json();
  expect(order).toMatchObject({ status: 'approved', transferRequestId: expect.any(String) });

  const payment = async () => {
    const list = await app.inject({ url, headers: KHACH });
    expect(list.json().items).toMatchObject([{ id: order.id, payment: { requestId: order.transferRequestId } }]);
    return list.json().items[0].payment;
  };
  const initial = await payment();
  expect(initial).toMatchObject({ status: 'pending', amountVnd: 1_500_000, code: expect.stringMatching(/^HD/) });
  return { app, project, order, payment, code: initial.code as string };
}

describe('G4 [2]: bằng chứng tiền mặt của phát sinh', () => {
  it('từ chối sai quyền, yêu cầu riêng, bằng chứng hoặc số tiền không hợp lệ trước khi ghi', async () => {
    const { app, project, order, payment } = await setupExport();
    const url = `/v1/bank-transfers/${order.transferRequestId}/cash`;
    const proof = { note: 'Đã nhận' };
    expect((await post(app, url, KHACH, proof)).statusCode).toBe(403);
    expect((await post(app, url, { 'x-dev-user': 'tho2:contractor' }, proof)).statusCode).toBe(404);
    const other = await post(app, '/v1/bank-transfers', THO, { description: 'Khoản riêng', amountVnd: 2000 });
    expect((await post(app, `/v1/bank-transfers/${other.json().id}/cash`, THO, proof)).statusCode).toBe(409);

    const missing = await post(app, url, THO, { note: '   ', photoIds: [] });
    expect(missing.statusCode).toBe(400);
    expect(missing.json().error.message).toBe('Cần ghi chú hoặc ảnh');
    for (const amountVnd of [undefined, 0, 1.5, 1_500_001]) {
      expect((await post(app, url, THO, { ...proof, full: false, amountVnd })).statusCode).toBe(400);
    }
    expect((await post(app, url, THO, { note: 'a'.repeat(501) })).statusCode).toBe(400);
    expect((await post(app, url, THO, { photoIds: Array(6).fill('id') })).statusCode).toBe(400);
    const m = multipart({ kind: 'survey' }, [fakeJpeg('survey')]);
    const upload = await app.inject({
      method: 'POST', url: `/v1/projects/${project.id}/photos`, headers: { ...THO, ...m.headers }, payload: m.payload,
    });
    expect((await post(app, url, THO, { ...proof, photoIds: [upload.json().items[0].id] })).statusCode).toBe(400);
    expect(await payment()).toMatchObject({ status: 'pending', transactions: [] });
  });

  it('lưu ghi chú hoặc ảnh, trả ảnh cho khách và gửi đúng hình thức từng lần sang biên nhận', async () => {
    const { app, project, order, payment, code } = await setupExport();
    const url = `/v1/bank-transfers/${order.transferRequestId}`;
    const cash = (body: object) => post(app, `${url}/cash`, THO, body);
    const first = await cash({ full: false, amountVnd: 300_000, note: '  Tại công trình  ' });
    expect(first.json()).toMatchObject({ status: 'partial', remainingVnd: 1_200_000 });
    expect((await cash({ full: false, amountVnd: 1_200_001, note: 'Đợt 2' })).statusCode).toBe(400);
    await post(app, '/v1/dev/bank-transfers/simulate', THO, { content: code, amountVnd: 1_000_000 });
    const m = multipart({ kind: 'payment' }, [fakeJpeg('cash')]);
    const upload = await app.inject({
      method: 'POST', url: `/v1/projects/${project.id}/photos`, headers: { ...THO, ...m.headers }, payload: m.payload,
    });
    const id = upload.json().items[0].id;
    const last = await cash({ photoIds: [id, id] });
    expect(last.json()).toMatchObject({ status: 'paid', receivedVnd: 1_500_000, remainingVnd: 0 });
    expect((await cash({ note: 'Lặp' })).statusCode).toBe(409);

    const { transactions } = await payment();
    expect(transactions).toHaveLength(3);
    expect(transactions).toEqual(expect.arrayContaining([
      expect.objectContaining({ method: 'cash', note: 'Tại công trình', amountVnd: 300_000 }),
      expect.objectContaining({ method: 'transfer', amountVnd: 1_000_000 }),
      expect.objectContaining({
        method: 'cash', amountVnd: 200_000, content: 'Tiền mặt',
        photos: [expect.objectContaining({ id, url: expect.any(String), thumbUrl: expect.any(String) })],
      }),
    ]));
    const own = (await app.inject({ url, headers: THO })).json();
    expect(own.transactions).toContainEqual(expect.objectContaining({
      provider: 'cash', proof: { photoIds: [id], recordedBy: 'tho1' }, raw: { cash: true },
    }));
    const guest = (await app.inject({ url, headers: KHACH })).json();
    for (const tx of guest.transactions) expect(tx).not.toHaveProperty('proof');
    const pdf = await app.inject({ url: `${url}/receipt.pdf`, headers: KHACH });
    const data = JSON.parse(pdf.body.replace('%PDF-fake receipt ', ''));
    expect(data.transactions.map((t: { method: string }) => t.method).sort()).toEqual(['cash', 'cash', 'transfer']);
  });
});

describe('G4 [3]: QR chuyển một phần', () => {
  it('thợ và khách chọn số tiền, giữ mã thanh toán và QR mặc định', async () => {
    const { app, order, code } = await setupExport();
    const url = `/v1/bank-transfers/${order.transferRequestId}`;
    const request = async () => (await app.inject({ url, headers: KHACH })).json().request;
    const qr = `${url}/qr.svg`;
    const render = vi.spyOn(QRCode, 'toString');
    try {
      const initial = await request();
      const selected = await app.inject({ url: `${qr}?amount=125000`, headers: KHACH });
      expect(selected.statusCode).toBe(200);
      expect(selected.headers['content-type']).toContain('image/svg+xml');
      const payload = parseTlv(String(render.mock.lastCall?.[0]));
      expect(payload['54']).toBe('125000');
      expect(parseTlv(payload['62']!)['08']).toBe(code);
      expect((await app.inject({ url: `${qr}?amount=125000`, headers: THO })).body).toBe(selected.body);
      expect(await request()).toEqual(initial);
      expect((await app.inject({ url: qr, headers: KHACH })).statusCode).toBe(200);
      expect(render.mock.lastCall?.[0]).toBe(initial.qrPayload);
    } finally {
      render.mockRestore();
    }
  });

  it('giới hạn theo số còn thiếu, từ chối sai định dạng, sai quyền và yêu cầu đã đủ', async () => {
    const { app, order } = await setupExport();
    const url = `/v1/bank-transfers/${order.transferRequestId}`;
    const qr = (query: string) => app.inject({ url: `${url}/qr.svg${query}`, headers: KHACH });
    const partial = await post(app, `${url}/cash`, THO, { full: false, amountVnd: 1_000_000, note: 'Lần 1' });
    expect(partial.json().remainingVnd).toBe(500_000);
    for (const amount of ['1', '500000']) expect((await qr(`?amount=${amount}`)).statusCode).toBe(200);
    for (const amount of ['', '0', '-1', '1.5', '1e3', 'abc', '2&amount=3', '500001']) {
      expect((await qr(`?amount=${amount}`)).statusCode).toBe(400);
    }
    const other = await app.inject({ url: `${url}/qr.svg?amount=1`, headers: { 'x-dev-user': 'kh2:client' } });
    expect(other.statusCode).toBe(404);
    expect((await post(app, `${url}/cash`, THO, { note: 'Lần 2' })).json().status).toBe('paid');
    expect((await qr('?amount=1')).statusCode).toBe(400);
    expect((await qr('')).statusCode).toBe(200);
  });

  it('yêu cầu riêng của thợ chỉ dùng QR đã lưu, kể cả sau khi huỷ', async () => {
    const app = await testApp({ env });
    const own = await post(app, '/v1/bank-transfers', THO, { description: 'Khoản riêng', amountVnd: 2000 });
    const url = `/v1/bank-transfers/${own.json().id}`;
    const custom = () => app.inject({ url: `${url}/qr.svg?amount=1000`, headers: THO });
    expect((await custom()).statusCode).toBe(400);
    expect((await post(app, `${url}/cancel`, THO)).json().status).toBe('cancelled');
    expect((await custom()).statusCode).toBe(400);
    expect((await app.inject({ url: `${url}/qr.svg`, headers: THO })).statusCode).toBe(200);
  });
});

describe('G4 [4]: thanh toán phát sinh bằng VietQR', () => {
  it('chuyển thiếu → QR bù → SePay báo đủ → xác nhận đợt thu và tải biên nhận, gửi lại webhook không cộng trùng', async () => {
    const { app, project, order, payment, code } = await setupExport();
    const url = `/v1/bank-transfers/${order.transferRequestId}`;
    const request = async () => (await app.inject({ url, headers: KHACH })).json().request;
    const receipt = () => app.inject({ url: `${url}/receipt.pdf`, headers: KHACH });
    const milestone = async () => {
      const res = await app.inject({ url: `/v1/projects/${project.id}/milestones`, headers: KHACH });
      return res.json().items.find((m: { changeOrderId?: string }) => m.changeOrderId === order.id);
    };
    const due = await milestone();
    expect(due).toMatchObject({ name: 'Phát sinh #1', amountVnd: 1_500_000, status: 'due' });
    expect(await request()).toMatchObject({
      projectId: project.id, milestoneId: due.id, description: 'Phát sinh #1: Vận chuyển', code, amountVnd: 1_500_000,
    });

    const first = await post(app, '/v1/dev/bank-transfers/simulate', THO, {
      content: code, amountVnd: 1_000_000, providerTxId: 'lan-1',
    });
    expect(first.statusCode).toBe(200);
    expect(await payment()).toMatchObject({
      status: 'partial', receivedVnd: 1_000_000, remainingVnd: 500_000, qrAmountVnd: 500_000,
      transactions: [{ providerTxId: 'lan-1', amountVnd: 1_000_000 }],
    });
    const qr = parseTlv((await request()).qrPayload);
    expect(qr['54']).toBe('500000');
    expect(parseTlv(qr['62']!)['08']).toBe(code);
    expect(await milestone()).toMatchObject({ id: due.id, status: 'due' });
    expect((await receipt()).statusCode).toBe(409);

    const webhook = () => post(app, '/v1/webhooks/sepay', { authorization: `Apikey ${env.SEPAY_WEBHOOK_API_KEY}` }, {
      id: 9002, gateway: 'MBBank', transactionDate: '2026-12-22 09:15:30', accountNumber: env.VIETQR_ACCOUNT_NO,
      transferType: 'in', content: `Thanh toan ${code}`, transferAmount: 500_000, referenceCode: 'FT9002',
    });
    const second = await webhook();
    expect(second.statusCode).toBe(200);
    expect(second.json()).toEqual({ success: true });
    const paid = await payment();
    expect(paid).toMatchObject({
      status: 'paid', paidAt: expect.any(String), receivedVnd: 1_500_000, remainingVnd: 0, overVnd: 0,
    });
    expect(paid.transactions).toHaveLength(2);
    expect(paid.transactions).toContainEqual(expect.objectContaining({ providerTxId: '9002', referenceCode: 'FT9002', amountVnd: 500_000 }));
    const confirmed = await milestone();
    expect(confirmed).toMatchObject({ id: due.id, status: 'confirmed', paidAt: paid.paidAt, confirmedAt: paid.paidAt });

    const retry = await webhook();
    expect(retry.statusCode).toBe(200);
    expect(retry.json()).toEqual({ success: true });
    expect(await payment()).toEqual(paid);
    expect(await milestone()).toEqual(confirmed);

    const pdf = await receipt();
    expect(pdf.statusCode).toBe(200);
    expect(pdf.headers['content-type']).toContain('application/pdf');
    expect(pdf.headers['content-disposition']).toContain(`bien-nhan-${code}.pdf`);
    // fakePython trả lại dữ liệu gateway gửi sang estimator để dựng PDF.
    const data = JSON.parse(pdf.body.replace('%PDF-fake receipt ', ''));
    expect(data).toMatchObject({ code, received_vnd: 1_500_000, remaining_vnd: 0, over_vnd: 0 });
    expect(data.transactions).toHaveLength(2);
  });

  it('SSE của khách chỉ nhận giao dịch và trạng thái của dự án, không nhận yêu cầu riêng cùng tài khoản', async () => {
    const { app, project, order, code } = await setupExport();
    const base = await app.listen({ port: 0, host: '127.0.0.1' });
    const ctl = new AbortController();
    try {
      const res = await fetch(`${base}/v1/projects/${project.id}/payment-events`, {
        headers: KHACH, signal: AbortSignal.any([ctl.signal, AbortSignal.timeout(4000)]),
      });
      expect(res.status).toBe(200);
      expect(res.headers.get('content-type')).toContain('text/event-stream');
      const reader = res.body!.pipeThrough(new TextDecoderStream()).getReader();
      const other = await post(app, '/v1/bank-transfers', THO, { description: 'Khoản riêng', amountVnd: 2000 });
      expect(other.statusCode).toBe(201);
      const simulate = (content: string, amountVnd: number) =>
        post(app, '/v1/dev/bank-transfers/simulate', THO, { content, amountVnd });
      expect((await simulate(other.json().code, 2000)).statusCode).toBe(200);
      const incoming = await simulate(code, 1_500_000);
      expect(incoming.statusCode).toBe(200);

      // Một khối SSE có thể bị chia giữa nhiều lần đọc HTTP.
      let buffer = '';
      const events = [];
      while (events.length < 2) {
        const chunk = await reader.read();
        if (chunk.done) throw new Error('SSE đóng trước khi nhận đủ sự kiện thanh toán');
        const blocks = (buffer + chunk.value).split('\n\n');
        buffer = blocks.pop()!;
        for (const block of blocks) {
          if (block.startsWith('event: transfer\n')) events.push(JSON.parse(block.split('data: ')[1]!));
        }
      }
      expect(events).toMatchObject([
        { type: 'transaction', requestId: order.transferRequestId, txId: incoming.json().tx.id, match: 'matched' },
        { type: 'request', requestId: order.transferRequestId, status: 'paid' },
      ]);
    } finally {
      ctl.abort();
      await app.close();
    }
  });
});
