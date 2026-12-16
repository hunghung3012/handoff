import { describe, expect, it } from 'vitest';
import { KHACH, NGUOI_LA, THO, fakeJpeg, multipart, post, setupContract, testApp } from './helpers.js';

type App = Awaited<ReturnType<typeof testApp>>;

/** Dự án đã bàn giao (đang bảo hành). */
async function toWarranty(app: App) {
  const c = await setupContract(app);
  await app.inject({ method: 'PUT', url: `/v1/projects/${c.project.id}/progress`, headers: THO, payload: { lines: [{ index: 0, percent: 100 }, { index: 1, percent: 100 }] } });
  expect((await post(app, `/v1/projects/${c.project.id}/handover`, KHACH)).json().status).toBe('warranty');
  return c.project.id;
}

describe('H3: bảo hành', () => {
  it('khách báo (kèm ảnh) → thợ nhận hẹn ngày → báo đã xử lý → khách chưa đạt → xử lý lại → đạt; chặn đóng dự án khi còn yêu cầu', async () => {
    const app = await testApp();
    const pid = await toWarranty(app);
    const m = multipart({ kind: 'handover' }, [fakeJpeg('tham-tran')]);
    const photoId = (await app.inject({ method: 'POST', url: `/v1/projects/${pid}/photos`, headers: { ...KHACH, ...m.headers }, payload: m.payload })).json().items[0].id;

    const c = await post(app, `/v1/projects/${pid}/warranty-claims`, KHACH, { note: 'Trần bị thấm', location: 'Phòng ngủ', photoId });
    expect(c.statusCode).toBe(201);
    expect(c.json()).toMatchObject({ seq: 1, status: 'open', photo: { id: photoId } });
    expect((await post(app, `/v1/projects/${pid}/warranty-claims`, THO, { note: 'x' })).statusCode).toBe(403);
    const id = c.json().id;

    // Còn yêu cầu → thợ chưa đóng dự án được.
    const blocked = await post(app, `/v1/projects/${pid}/close`, THO);
    expect(blocked.statusCode).toBe(409);
    expect(blocked.json().error.details.items).toEqual([1]);

    expect((await post(app, `/v1/warranty-claims/${id}/close`, KHACH)).json().error.code).toBe('INVALID_TRANSITION');
    const acc = await post(app, `/v1/warranty-claims/${id}/accept`, THO, { visitAt: '2026-12-20T09:00:00+07:00', note: 'Sáng thứ 7 qua' });
    expect(acc.json()).toMatchObject({ status: 'accepted', visitAt: '2026-12-20T02:00:00.000Z', contractorNote: 'Sáng thứ 7 qua' });
    expect((await post(app, `/v1/warranty-claims/${id}/resolve`, THO, { note: 'Đã chống thấm lại' })).json().status).toBe('resolved');
    expect((await post(app, `/v1/warranty-claims/${id}/reopen`, KHACH)).json()).toMatchObject({ status: 'accepted', reopenCount: 1 });
    await post(app, `/v1/warranty-claims/${id}/resolve`, THO);
    expect((await post(app, `/v1/warranty-claims/${id}/close`, KHACH)).json().status).toBe('closed');

    const list = (await app.inject({ url: `/v1/projects/${pid}/warranty-claims`, headers: THO })).json().items;
    expect(list[0].photo.thumbUrl).toMatch(/^fake:\/\//);
    expect((await app.inject({ url: `/v1/projects/${pid}/warranty-claims`, headers: NGUOI_LA })).statusCode).toBe(404);
    expect((await post(app, `/v1/projects/${pid}/close`, THO)).json().status).toBe('closed');
    // Đóng dự án rồi thì hết bảo hành.
    expect((await post(app, `/v1/projects/${pid}/warranty-claims`, KHACH, { note: 'x' })).statusCode).toBe(409);
  });

  it('thợ từ chối phải có lý do (không chặn đóng dự án); chưa bàn giao thì chưa báo bảo hành', async () => {
    const app = await testApp();
    const { project } = await setupContract(app);
    expect((await post(app, `/v1/projects/${project.id}/warranty-claims`, KHACH, { note: 'x' })).statusCode).toBe(409);

    const app2 = await testApp();
    const pid = await toWarranty(app2);
    const c = (await post(app2, `/v1/projects/${pid}/warranty-claims`, KHACH, { note: 'Bóng đèn hỏng' })).json();
    expect((await post(app2, `/v1/warranty-claims/${c.id}/reject`, THO, {})).statusCode).toBe(400);
    expect((await post(app2, `/v1/warranty-claims/${c.id}/reject`, THO, { reason: 'Thiết bị điện không thuộc hợp đồng' })).json())
      .toMatchObject({ status: 'rejected', rejectReason: 'Thiết bị điện không thuộc hợp đồng' });
    expect((await post(app2, `/v1/projects/${pid}/close`, THO)).json().status).toBe('closed');
  });
});
