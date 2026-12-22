/**
 * G4 [5]: các trường hợp đã được kiểm tra ở file khác:
 * - change-order-qr.test.ts: tiền mặt một phần và trả nốt, bằng chứng, quyền, lỗi 400/409,
 *   method trong lịch sử và biên nhận, QR theo amount (TLV 54, vượt số còn thiếu).
 * - bank-transfers.test.ts: chuyển khoản cộng với tiền mặt, xác nhận đợt, tin sau commit
 *   cho ingest/assign/cash và webhook vẫn thành công khi chat lỗi.
 * - chats-ws.test.ts: chuyển khoản giả lập, payload, chống trùng, message.new cho cả hai bên,
 *   chưa đọc và chặn trả lời tin hệ thống.
 * - chats-store.test.ts: lưu và đọc lại proof và system.
 */
import { describe, expect, it } from 'vitest';
import { KHACH, THO, post, setupContract, testApp } from './helpers.js';

const env = {
  VIETQR_BANK_BIN: '970422',
  VIETQR_ACCOUNT_NO: '0123456789',
  VIETQR_ACCOUNT_NAME: 'Nguyen Van Tho',
  SEPAY_WEBHOOK_API_KEY: 'khoa-test',
};

/** G4 [5]: xuất phát sinh chưa nhận tiền và đọc lịch sử chat từ phía khách. */
async function setupPayment() {
  const app = await testApp({ env });
  const { project } = await setupContract(app);
  const draft = await post(app, `/v1/projects/${project.id}/change-orders`, THO, {
    kind: 'manual', reason: 'Vận chuyển vật liệu', amountVnd: 750_000,
  });
  const order = (await post(app, `/v1/change-orders/${draft.json().id}/export`, THO)).json();
  const url = `/v1/bank-transfers/${order.transferRequestId}`;
  const { request } = (await app.inject({ url, headers: THO })).json();
  const messages = async () => {
    const chat = await post(app, `/v1/chats/by-project/${project.id}`, KHACH);
    return (await app.inject({ url: `/v1/chats/${chat.json().id}/messages`, headers: KHACH })).json().items;
  };
  return { app, project, order, request, url, messages };
}

describe('G4 [1]: địa điểm nhận tiền mặt', () => {
  const point = { lat: 21.028, lng: 105.834, addressText: '12 Tràng Tiền, Hà Nội' };

  it('lưu địa điểm trong lịch sử, chỉ gửi toạ độ và địa chỉ vào chat, gửi địa chỉ sang biên nhận', async () => {
    const { app, project, url, messages } = await setupPayment();
    const location = { ...point, provider: 'fake', placeId: 'test-place' };
    const paid = await post(app, `${url}/cash`, THO, { note: 'Đã nhận', location });
    expect(paid.statusCode).toBe(200);

    const list = await app.inject({ url: `/v1/projects/${project.id}/change-orders`, headers: KHACH });
    const [tx] = list.json().items[0].payment.transactions;
    expect(tx.method).toBe('cash');
    expect(tx.location).toEqual({ ...location, source: 'map' });
    const [message] = await messages();
    expect(message.system.location).toEqual(point);

    for (const headers of [THO, KHACH]) {
      const pdf = await app.inject({ url: `${url}/receipt.pdf`, headers });
      expect(pdf.statusCode).toBe(200);
      const data = JSON.parse(pdf.body.replace('%PDF-fake receipt ', ''));
      expect(data.transactions).toMatchObject([{ method: 'cash', location_text: point.addressText }]);
    }
  });

  it('trả 400 khi địa điểm sai hoặc chỉ có địa điểm, vẫn ghi được khi bỏ địa điểm', async () => {
    const { app, url, messages } = await setupPayment();
    const note = 'Đã nhận';
    for (const location of [{ ...point, lat: 91 }, { ...point, addressText: '   ' }]) {
      expect((await post(app, `${url}/cash`, THO, { note, location })).statusCode).toBe(400);
    }
    expect((await post(app, `${url}/cash`, THO, { location: point })).statusCode).toBe(400);
    expect(await messages()).toEqual([]);
    expect((await post(app, `${url}/cash`, THO, { note })).statusCode).toBe(200);
    const [message] = await messages();
    expect(message.system).not.toHaveProperty('location');
  });
});

describe('G4 [5]: tin thanh toán phát sinh trong lịch sử của khách', () => {
  it('nhận toàn bộ bằng tiền mặt ngay lần đầu → xác nhận đợt và tạo đúng một tin tiền mặt', async () => {
    const { app, project, order, request, url, messages } = await setupPayment();
    const note = 'Nhận tại công trình';
    const paid = await post(app, `${url}/cash`, THO, { full: true, note });
    expect(paid.json()).toMatchObject({ status: 'paid', receivedVnd: 750_000, remainingVnd: 0 });
    const milestones = await app.inject({ url: `/v1/projects/${project.id}/milestones`, headers: KHACH });
    expect(milestones.json().items).toContainEqual(expect.objectContaining({
      changeOrderId: order.id, status: 'confirmed', paidNote: `Tiền mặt ${request.code}`,
    }));
    expect(await messages()).toMatchObject([{
      senderRole: 'system',
      system: {
        type: 'payment', method: 'cash', changeOrderId: order.id, requestId: request.id,
        amountVnd: 750_000, receivedVnd: 750_000, remainingVnd: 0, status: 'paid', note,
      },
    }]);
  });

  it('gửi lại webhook SePay giữ nguyên tin đầu tiên cùng mã tham chiếu ngân hàng', async () => {
    const { app, request, messages } = await setupPayment();
    const webhook = () => post(app, '/v1/webhooks/sepay', { authorization: `Apikey ${env.SEPAY_WEBHOOK_API_KEY}` }, {
      id: 9005, gateway: 'MBBank', transactionDate: '2026-12-22 09:15:30', accountNumber: env.VIETQR_ACCOUNT_NO,
      transferType: 'in', content: `Thanh toan ${request.code}`, transferAmount: 750_000, referenceCode: 'FT9005',
    });
    expect((await webhook()).statusCode).toBe(200);
    const first = await messages();
    expect(first).toMatchObject([{
      senderRole: 'system',
      system: {
        method: 'transfer', requestId: request.id, gateway: 'MBBank',
        referenceCode: 'FT9005', transactionAt: '2026-12-22T02:15:30.000Z',
      },
    }]);
    expect((await webhook()).statusCode).toBe(200);
    expect(await messages()).toEqual(first);
  });
});
