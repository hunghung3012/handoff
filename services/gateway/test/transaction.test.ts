import { describe, expect, it } from 'vitest';
import { KHACH, THO, post, setupEstimate, testApp, testStore } from './helpers.js';

/** Chỉ Postgres có rollback thật (pnpm test:pg); bản memory chạy fn trực tiếp, không rollback. */
describe.runIf(process.env.TEST_STORE === 'postgres')('transaction (Postgres)', () => {
  it('duyệt báo giá lỗi giữa chừng (estimator hỏng lúc chia đợt) → không ghi gì', async () => {
    const store = await testStore();
    const app = await testApp({ store });
    const { project, estimate } = await setupEstimate(app);
    const q = (await post(app, `/v1/projects/${project.id}/quotes`, THO, { estimateId: estimate.id })).json();
    await post(app, `/v1/quotes/${q.id}/send`, THO);

    const broken = await testApp({
      store,
      python: { paymentsSchedule: async () => { throw new Error('estimator down'); } },
    });
    const r = await post(broken, `/v1/quotes/${q.id}/approve`, KHACH);
    expect(r.statusCode).toBe(500);

    // Không có gì được ghi: báo giá vẫn sent, dự án vẫn quoted, chưa có HĐ / đợt.
    expect((await app.inject({ url: `/v1/quotes/${q.id}`, headers: KHACH })).json().status).toBe('sent');
    const p = (await app.inject({ url: `/v1/projects/${project.id}`, headers: THO })).json();
    expect(p.status).toBe('quoted');
    expect(p.contract).toBeUndefined();
    expect((await app.inject({ url: `/v1/projects/${project.id}/milestones`, headers: THO })).json().items).toHaveLength(0);

    // Estimator chạy lại → duyệt được.
    expect((await post(app, `/v1/quotes/${q.id}/approve`, KHACH)).json().status).toBe('approved');
  });
});
