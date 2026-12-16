import { describe, expect, it } from 'vitest';
import { KHACH, NGUOI_LA, THO, post, setupContract, testApp } from './helpers.js';
import { summarize } from '../src/modules/reviews/reviews.service.js';

describe('H4: đánh giá thợ', () => {
  it('chỉ sau bàn giao; khách đánh giá + sửa; thợ trả lời 1 lần; điểm hiện trên thẻ thợ và hồ sơ', async () => {
    const app = await testApp();
    await app.inject({ method: 'PUT', url: '/v1/me/profile', headers: THO, payload: { displayName: 'Thợ Hùng' } });
    const { project } = await setupContract(app);
    const pid = project.id;
    const put = (h: Record<string, string>, payload: object) => app.inject({ method: 'PUT', url: `/v1/projects/${pid}/review`, headers: h, payload });

    expect((await put(KHACH, { rating: 5 })).statusCode).toBe(409); // chưa bàn giao
    await app.inject({ method: 'PUT', url: `/v1/projects/${pid}/progress`, headers: THO, payload: { lines: [{ index: 0, percent: 100 }, { index: 1, percent: 100 }] } });
    await post(app, `/v1/projects/${pid}/handover`, KHACH);

    expect((await put(KHACH, { rating: 6 })).statusCode).toBe(400);
    expect((await put(THO, { rating: 5 })).statusCode).toBe(403);
    const r = await put(KHACH, { rating: 4, quality: 5, punctuality: 3, comment: 'Làm kỹ, hơi trễ 2 ngày' });
    expect(r.json()).toMatchObject({ rating: 4, quality: 5, punctuality: 3, contractorId: 'tho1' });
    const again = await put(KHACH, { rating: 5, comment: 'Bảo hành nhanh' });
    expect(again.json()).toMatchObject({ id: r.json().id, rating: 5, comment: 'Bảo hành nhanh' });

    expect((await post(app, `/v1/projects/${pid}/review/reply`, THO, { reply: 'Cảm ơn anh' })).json().reply).toBe('Cảm ơn anh');
    expect((await post(app, `/v1/projects/${pid}/review/reply`, THO, { reply: 'lần 2' })).statusCode).toBe(409);

    expect((await app.inject({ url: `/v1/projects/${pid}/review`, headers: THO })).json().review.rating).toBe(5);
    expect((await app.inject({ url: `/v1/projects/${pid}/review`, headers: NGUOI_LA })).statusCode).toBe(404);
    expect((await app.inject({ url: `/v1/projects/${pid}/contractor`, headers: KHACH })).json().rating).toEqual({ average: 5, count: 1 });
    expect((await app.inject({ url: '/v1/me/profile', headers: THO })).json().rating).toEqual({ average: 5, count: 1 });
  });

  it('trung bình 1 số lẻ', () => {
    expect(summarize([])).toEqual({ average: null, count: 0 });
    expect(summarize([{ rating: 5 }, { rating: 4 }, { rating: 4 }])).toEqual({ average: 4.3, count: 3 });
  });
});
