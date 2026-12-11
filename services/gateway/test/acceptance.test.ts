import { describe, expect, it } from 'vitest';
import { KHACH, THO, post, setupContract, setupProject, testApp } from './helpers.js';

async function toAcceptance(app: Awaited<ReturnType<typeof testApp>>) {
  const c = await setupContract(app);
  await app.inject({
    method: 'PUT', url: `/v1/projects/${c.project.id}/progress`, headers: THO,
    payload: { lines: [{ index: 0, percent: 100 }, { index: 1, percent: 100 }] },
  });
  return c;
}

describe('H1: nghiệm thu, bàn giao, bảo hành, đóng dự án', () => {
  it('punch list open → fixed → (mở lại) → closed → khách nhận bàn giao → bảo hành → thợ đóng → đợt BH đến hạn', async () => {
    const app = await testApp();
    const { project } = await toAcceptance(app);
    const pid = project.id;

    const a = await post(app, `/v1/projects/${pid}/punch-items`, KHACH, { note: 'Gạch góc bị mẻ', location: 'Góc trái cửa' });
    expect(a.statusCode).toBe(201);
    expect(a.json()).toMatchObject({ seq: 1, status: 'open' });
    expect((await post(app, `/v1/projects/${pid}/punch-items`, THO, { note: 'x' })).statusCode).toBe(403);

    // Còn lỗi → chưa nhận bàn giao được.
    const blocked = await post(app, `/v1/projects/${pid}/handover`, KHACH);
    expect(blocked.statusCode).toBe(409);
    expect(blocked.json().error.details.items).toEqual([1]);

    const id = a.json().id;
    expect((await post(app, `/v1/punch-items/${id}/close`, KHACH)).json().error.code).toBe('INVALID_TRANSITION');
    expect((await post(app, `/v1/punch-items/${id}/fix`, THO, { note: 'Đã thay viên gạch' })).json()).toMatchObject({ status: 'fixed', fixNote: 'Đã thay viên gạch' });
    expect((await post(app, `/v1/punch-items/${id}/reopen`, KHACH)).json()).toMatchObject({ status: 'open', reopenCount: 1 });
    await post(app, `/v1/punch-items/${id}/fix`, THO);
    expect((await post(app, `/v1/punch-items/${id}/close`, KHACH)).json().status).toBe('closed');

    const h = await post(app, `/v1/projects/${pid}/handover`, KHACH);
    expect(h.json().status).toBe('warranty');
    // Bảo hành 12 tháng (mặc định điều khoản báo giá).
    const months = (new Date(h.json().warrantyUntil).getTime() - new Date(h.json().handedOverAt).getTime()) / 86_400_000;
    expect(months).toBeGreaterThan(360);
    // Sau bàn giao không ghi punch nữa (là bảo hành).
    expect((await post(app, `/v1/projects/${pid}/punch-items`, KHACH, { note: 'x' })).statusCode).toBe(409);

    let ms = (await app.inject({ url: `/v1/projects/${pid}/milestones`, headers: THO })).json().items;
    expect(ms.at(-1)).toMatchObject({ retention: true, status: 'upcoming' });
    expect((await post(app, `/v1/projects/${pid}/close`, KHACH)).statusCode).toBe(403);
    expect((await post(app, `/v1/projects/${pid}/close`, THO)).json().status).toBe('closed');
    ms = (await app.inject({ url: `/v1/projects/${pid}/milestones`, headers: THO })).json().items;
    expect(ms.at(-1)).toMatchObject({ retention: true, status: 'due' });
  });

  it('huỷ chỉ được trước khi ký', async () => {
    const app = await testApp();
    const { project } = await setupProject(app);
    expect((await post(app, `/v1/projects/${project.id}/cancel`, THO)).json().status).toBe('cancelled');
    const app2 = await testApp();
    const c = await setupContract(app2);
    expect((await post(app2, `/v1/projects/${c.project.id}/cancel`, THO)).json().error.code).toBe('INVALID_TRANSITION');
  });
});
