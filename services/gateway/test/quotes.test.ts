import { describe, expect, it, vi } from 'vitest';
import { KHACH, NGUOI_LA, THO, post, setupEstimate, testApp } from './helpers.js';

describe('E1, E3, E5: báo giá', () => {
  it('nháp → gửi → khách yêu cầu sửa → v2 → gửi → duyệt: khoá snapshot, dự án contracted', async () => {
    const app = await testApp();
    const { project, estimate } = await setupEstimate(app);

    const q1 = await post(app, `/v1/projects/${project.id}/quotes`, THO, { estimateId: estimate.id, terms: { validDays: 7 } });
    expect(q1.statusCode).toBe(201);
    expect(q1.json()).toMatchObject({ version: 1, status: 'draft', priceTier: 'median', amountVnd: 4848133 });
    expect(q1.json().terms.paymentPlan.map((p: { percent: number }) => p.percent)).toEqual([30, 40, 25, 5]);
    expect(q1.json().lines[0]).toMatchObject({ room: 'Phòng ngủ', quantity: '12.00' });

    // Khách không thấy nháp; chỉ 1 báo giá mở cùng lúc.
    expect((await app.inject({ url: `/v1/projects/${project.id}/quotes`, headers: KHACH })).json().items).toHaveLength(0);
    expect((await post(app, `/v1/projects/${project.id}/quotes`, THO, { estimateId: estimate.id })).statusCode).toBe(409);

    // Nháp sửa được: đổi mức giá → giá trị đổi theo (chọn, không tính).
    const upd = await app.inject({ method: 'PATCH', url: `/v1/quotes/${q1.json().id}`, headers: THO, payload: { priceTier: 'max', terms: { warrantyMonths: 24 } } });
    expect(upd.json()).toMatchObject({ priceTier: 'max', amountVnd: 7000000 });
    expect(upd.json().terms).toMatchObject({ warrantyMonths: 24, validDays: 7 });

    const sent = await post(app, `/v1/quotes/${q1.json().id}/send`, THO);
    expect(sent.json().status).toBe('sent');
    expect((await app.inject({ url: `/v1/projects/${project.id}`, headers: THO })).json().status).toBe('quoted');
    // Đã gửi thì không sửa được.
    const locked = await app.inject({ method: 'PATCH', url: `/v1/quotes/${q1.json().id}`, headers: THO, payload: { priceTier: 'min' } });
    expect(locked.json().error.code).toBe('INVALID_TRANSITION');
    // Thợ không duyệt hộ khách; người lạ không thấy.
    expect((await post(app, `/v1/quotes/${q1.json().id}/approve`, THO)).statusCode).toBe(403);
    expect((await post(app, `/v1/quotes/${q1.json().id}/approve`, NGUOI_LA)).statusCode).toBe(404);

    const rr = await post(app, `/v1/quotes/${q1.json().id}/request-revision`, KHACH, { note: 'Giảm giá gạch' });
    expect(rr.json()).toMatchObject({ status: 'revision_requested', clientNote: 'Giảm giá gạch' });

    const q2 = await post(app, `/v1/quotes/${q1.json().id}/revise`, THO, { priceTier: 'median' });
    expect(q2.statusCode).toBe(201);
    expect(q2.json()).toMatchObject({ version: 2, status: 'draft', previousId: q1.json().id, amountVnd: 4848133 });
    expect(q2.json().terms.warrantyMonths).toBe(24);

    await post(app, `/v1/quotes/${q2.json().id}/send`, THO);
    const ok = await post(app, `/v1/quotes/${q2.json().id}/approve`, KHACH, { note: 'Đồng ý' });
    expect(ok.json().status).toBe('approved');
    expect(ok.json().snapshotHash).toMatch(/^[0-9a-f]{64}$/);

    const p = (await app.inject({ url: `/v1/projects/${project.id}`, headers: KHACH })).json();
    expect(p.status).toBe('contracted');
    expect(p.contract).toMatchObject({ quoteId: q2.json().id, amountVnd: 4848133 });

    // Bất biến: không sửa, không gửi lại, không sửa lại thành version mới.
    expect((await app.inject({ method: 'PATCH', url: `/v1/quotes/${q2.json().id}`, headers: THO, payload: {} })).statusCode).toBe(409);
    expect((await post(app, `/v1/quotes/${q2.json().id}/reject`, KHACH)).json().error.code).toBe('INVALID_TRANSITION');
    expect((await post(app, `/v1/quotes/${q2.json().id}/revise`, THO)).statusCode).toBe(409);
    expect((await post(app, `/v1/projects/${project.id}/quotes`, THO, { estimateId: estimate.id })).statusCode).toBe(409);
    expect((await app.inject({ url: `/v1/quotes/${q2.json().id}/verify`, headers: KHACH })).json().intact).toBe(true);

    // Khách thấy v1 (yêu cầu sửa) + v2 (duyệt), mới nhất trước.
    const list = (await app.inject({ url: `/v1/projects/${project.id}/quotes`, headers: KHACH })).json().items;
    expect(list.map((q: { version: number; status: string }) => `${q.version}:${q.status}`)).toEqual(['2:approved', '1:revision_requested']);
  });

  it('khách từ chối → thợ sửa lại; quá hạn hiệu lực → expired, không duyệt được', async () => {
    const app = await testApp();
    const { project, estimate } = await setupEstimate(app);
    const q1 = (await post(app, `/v1/projects/${project.id}/quotes`, THO, { estimateId: estimate.id, terms: { validDays: 1 } })).json();
    await post(app, `/v1/quotes/${q1.id}/send`, THO);
    expect((await post(app, `/v1/quotes/${q1.id}/reject`, KHACH, { note: 'Đắt' })).json().status).toBe('rejected');
    const q2 = (await post(app, `/v1/quotes/${q1.id}/revise`, THO)).json();
    await post(app, `/v1/quotes/${q2.id}/send`, THO);

    vi.useFakeTimers({ toFake: ['Date'] });
    vi.setSystemTime(Date.now() + 2 * 86_400_000);
    try {
      const late = await post(app, `/v1/quotes/${q2.id}/approve`, KHACH);
      expect(late.json().error.code).toBe('INVALID_TRANSITION');
      expect((await app.inject({ url: `/v1/quotes/${q2.id}`, headers: KHACH })).json().status).toBe('expired');
      expect((await post(app, `/v1/quotes/${q2.id}/revise`, THO)).json()).toMatchObject({ version: 3, status: 'draft' });
    } finally {
      vi.useRealTimers();
    }
  });

  it('kế hoạch thanh toán phải đủ 100%; dự toán của dự án khác → 404', async () => {
    const app = await testApp();
    const { project, estimate } = await setupEstimate(app);
    const bad = await post(app, `/v1/projects/${project.id}/quotes`, THO, {
      estimateId: estimate.id,
      terms: { paymentPlan: [{ name: 'Một lần', percent: 90, trigger: { type: 'signing' } }] },
    });
    expect(bad.statusCode).toBe(400);
    const other = await post(app, `/v1/projects/${project.id}/quotes`, THO, { estimateId: 'khong-co' });
    expect(other.statusCode).toBe(404);
  });

  it('tên, lời giới thiệu, thời gian thi công (như Proposal app cũ): giữ khi sửa phần khác, ngày sai → 400', async () => {
    const app = await testApp();
    const { project, estimate } = await setupEstimate(app);
    const terms = { title: 'Sơn lại phòng ngủ', intro: 'Kính gửi anh Nam', startDate: '2027-01-05', endDate: '2027-01-20' };
    const q = (await post(app, `/v1/projects/${project.id}/quotes`, THO, { estimateId: estimate.id, terms })).json();
    expect(q.terms).toMatchObject(terms);
    const upd = await app.inject({ method: 'PATCH', url: `/v1/quotes/${q.id}`, headers: THO, payload: { terms: { warrantyMonths: 24 } } });
    expect(upd.json().terms).toMatchObject({ ...terms, warrantyMonths: 24 });
    const bad = await app.inject({ method: 'PATCH', url: `/v1/quotes/${q.id}`, headers: THO, payload: { terms: { endDate: '2027-01-01' } } });
    expect(bad.statusCode).toBe(400);
  });

  it('GET /v1/quotes: mọi báo giá kèm tên dự án; khách không thấy nháp', async () => {
    const app = await testApp();
    const { project, estimate } = await setupEstimate(app);
    const q = (await post(app, `/v1/projects/${project.id}/quotes`, THO, { estimateId: estimate.id })).json();
    const mine = (await app.inject({ url: '/v1/quotes', headers: THO })).json().items;
    expect(mine).toHaveLength(1);
    expect(mine[0]).toMatchObject({ id: q.id, projectName: 'Nhà anh An', status: 'draft' });
    expect((await app.inject({ url: '/v1/quotes', headers: KHACH })).json().items).toHaveLength(0);
    await post(app, `/v1/quotes/${q.id}/send`, THO);
    expect((await app.inject({ url: '/v1/quotes', headers: KHACH })).json().items).toHaveLength(1);
  });
});
