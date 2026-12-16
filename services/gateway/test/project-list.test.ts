import { describe, expect, it } from 'vitest';
import { KHACH, THO, post, setupEstimate, testApp } from './helpers.js';

/** Thẻ dự án (giao diện app cũ): tên bên kia + giá trị chọn từ HĐ / báo giá / dự toán, không tự tính. */
describe('danh sách dự án có tóm tắt', () => {
  it('thợ: dự toán → báo giá nháp; khách: không thấy nháp, thấy báo giá đã gửi', async () => {
    const app = await testApp();
    const { project, estimate } = await setupEstimate(app);
    const list = async (h: Record<string, string>) =>
      (await app.inject({ url: '/v1/projects', headers: h })).json().items.find((p: { id: string }) => p.id === project.id);

    const e = (await app.inject({ url: `/v1/estimates/${estimate.id}`, headers: THO })).json();
    expect(await list(THO)).toMatchObject({ counterpartName: expect.any(String), valueSource: 'estimate', valueVnd: e.result.totals.total.median });

    const q = (await post(app, `/v1/projects/${project.id}/quotes`, THO, { estimateId: estimate.id, priceTier: 'max' })).json();
    expect(await list(THO)).toMatchObject({ valueSource: 'quote', valueVnd: q.amountVnd });

    await post(app, `/v1/quotes/${q.id}/send`, THO);
    const seen = await list(KHACH);
    expect(seen).toMatchObject({ valueSource: 'quote', valueVnd: q.amountVnd });
    // Thợ chưa có hồ sơ (test) thì chưa có tên hiển thị cho khách.

    await post(app, `/v1/quotes/${q.id}/approve`, KHACH);
    expect(await list(THO)).toMatchObject({ valueSource: 'contract', valueVnd: q.amountVnd, status: 'contracted' });
  });
});
