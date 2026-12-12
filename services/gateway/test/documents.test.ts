import { describe, expect, it } from 'vitest';
import { KHACH, NGUOI_LA, THO, post, setupContract, setupEstimate, testApp } from './helpers.js';

const body = (r: { rawPayload: Buffer }) => JSON.parse(r.rawPayload.toString().replace(/^%PDF-fake \w+ /, ''));

describe('E6, H2: PDF', () => {
  it('báo giá: gửi estimator dữ liệu snake_case; khách không tải được bản nháp', async () => {
    const app = await testApp();
    const { project, estimate } = await setupEstimate(app);
    const q = (await post(app, `/v1/projects/${project.id}/quotes`, THO, { estimateId: estimate.id })).json();
    const r = await app.inject({ url: `/v1/quotes/${q.id}/pdf`, headers: THO });
    expect(r.statusCode).toBe(200);
    expect(r.headers['content-type']).toBe('application/pdf');
    expect(r.headers['content-disposition']).toContain('bao-gia-v1.pdf');
    const b = body(r);
    expect(b.client).toMatchObject({ name: 'Anh An', phone: '+84901234567' });
    expect(b.quote).toMatchObject({ version: 1, price_tier: 'median', amount_vnd: 4848133 });
    expect(b.quote.terms.payment_plan).toHaveLength(4);
    expect((await app.inject({ url: `/v1/quotes/${q.id}/pdf`, headers: KHACH })).statusCode).toBe(404);
  });

  it('hợp đồng có lịch đợt; biên bản có punch list; người lạ không tải được; chưa ký → 409', async () => {
    const app = await testApp();
    const { project } = await setupContract(app);
    const c = await app.inject({ url: `/v1/projects/${project.id}/contract.pdf`, headers: KHACH });
    expect(c.statusCode).toBe(200);
    const cb = body(c);
    expect(cb.contract.amount_vnd).toBe(4848133);
    expect(cb.milestones.map((m: { amount_vnd: number }) => m.amount_vnd)).toEqual([1454440, 1939253, 1212033, 242407]);
    expect(cb.change_orders).toEqual([]);

    await app.inject({ method: 'PUT', url: `/v1/projects/${project.id}/progress`, headers: THO, payload: { lines: [{ index: 0, percent: 100 }, { index: 1, percent: 100 }] } });
    await post(app, `/v1/projects/${project.id}/punch-items`, KHACH, { note: 'Sơn loang' });
    const a = await app.inject({ url: `/v1/projects/${project.id}/acceptance.pdf`, headers: THO });
    expect(body(a)).toMatchObject({ status: 'acceptance', progress_pct: '100.00', punch_items: [{ seq: 1, note: 'Sơn loang', status: 'open' }] });
    expect((await app.inject({ url: `/v1/projects/${project.id}/contract.pdf`, headers: NGUOI_LA })).statusCode).toBe(404);

    const app2 = await testApp();
    const e = await setupEstimate(app2);
    expect((await app2.inject({ url: `/v1/projects/${e.project.id}/contract.pdf`, headers: THO })).statusCode).toBe(409);
  });
});
