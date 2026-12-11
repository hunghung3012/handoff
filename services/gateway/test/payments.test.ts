import { describe, expect, it, vi } from 'vitest';
import { KHACH, THO, post, setupContract, testApp } from './helpers.js';

type M = { id: string; seq: number; status: string; amountVnd: number; name: string };

describe('G1–G3 + F1: đợt thanh toán + tiến độ', () => {
  it('duyệt báo giá → 4 đợt 30/40/25/5 (tổng đúng bằng HĐ), đợt ký mở ngay; khách trả → thợ xác nhận', async () => {
    const app = await testApp();
    const { project } = await setupContract(app);
    const ms: M[] = (await app.inject({ url: `/v1/projects/${project.id}/milestones`, headers: KHACH })).json().items;
    expect(ms.map((m) => m.amountVnd)).toEqual([1454440, 1939253, 1212033, 242407]);
    expect(ms.map((m) => m.status)).toEqual(['due', 'upcoming', 'upcoming', 'upcoming']);

    const m1 = ms[0]!;
    expect((await post(app, `/v1/milestones/${m1.id}/confirm`, THO)).json().error.code).toBe('INVALID_TRANSITION');
    expect((await post(app, `/v1/milestones/${m1.id}/pay`, THO)).statusCode).toBe(403);
    const paid = await post(app, `/v1/milestones/${m1.id}/pay`, KHACH, { note: 'CK Vietcombank' });
    expect(paid.json()).toMatchObject({ status: 'client_paid', paidNote: 'CK Vietcombank' });
    expect((await post(app, `/v1/milestones/${m1.id}/confirm`, KHACH)).statusCode).toBe(403);
    expect((await post(app, `/v1/milestones/${m1.id}/confirm`, THO)).json().status).toBe('confirmed');
    // Đợt chưa tới mốc thì chưa trả được.
    expect((await post(app, `/v1/milestones/${ms[1]!.id}/pay`, KHACH)).json().error.code).toBe('INVALID_TRANSITION');
  });

  it('tiến độ theo trọng số → 50% mở đợt 2, 100% mở đợt 3 + dự án sang nghiệm thu; giữ BH chờ đóng dự án', async () => {
    const app = await testApp();
    const { project } = await setupContract(app);
    const url = `/v1/projects/${project.id}/progress`;

    const before = (await app.inject({ url, headers: KHACH })).json();
    expect(before.lines).toHaveLength(2);
    expect(before.overallPct).toBe('0.00');

    const half = await app.inject({ method: 'PUT', url, headers: THO, payload: { lines: [{ index: 0, percent: 100 }], note: 'Lát xong sàn' } });
    expect(half.json().overallPct).toBe('50.00');
    expect((await app.inject({ url: `/v1/projects/${project.id}`, headers: THO })).json().status).toBe('in_progress');
    let ms: M[] = (await app.inject({ url: `/v1/projects/${project.id}/milestones`, headers: THO })).json().items;
    expect(ms.map((m) => m.status)).toEqual(['due', 'due', 'upcoming', 'upcoming']);

    const done = await app.inject({ method: 'PUT', url, headers: THO, payload: { lines: [{ index: 1, percent: 100 }] } });
    expect(done.json().overallPct).toBe('100.00');
    expect(done.json().history).toHaveLength(2);
    expect((await app.inject({ url: `/v1/projects/${project.id}`, headers: THO })).json().status).toBe('acceptance');
    ms = (await app.inject({ url: `/v1/projects/${project.id}/milestones`, headers: THO })).json().items;
    expect(ms.map((m) => m.status)).toEqual(['due', 'due', 'due', 'upcoming']);

    // Nghiệm thu rồi thì không cập nhật tiến độ nữa; khách không cập nhật được.
    expect((await app.inject({ method: 'PUT', url, headers: THO, payload: { lines: [{ index: 0, percent: 90 }] } })).statusCode).toBe(409);
    expect((await app.inject({ method: 'PUT', url, headers: KHACH, payload: { lines: [{ index: 0, percent: 90 }] } })).statusCode).toBe(403);
  });

  it('quá 7 ngày chưa trả → overdue, vẫn trả được', async () => {
    const app = await testApp();
    const { project } = await setupContract(app);
    vi.useFakeTimers({ toFake: ['Date'] });
    vi.setSystemTime(Date.now() + 8 * 86_400_000);
    try {
      const ms: M[] = (await app.inject({ url: `/v1/projects/${project.id}/milestones`, headers: KHACH })).json().items;
      expect(ms[0]!.status).toBe('overdue');
      expect((await post(app, `/v1/milestones/${ms[0]!.id}/pay`, KHACH)).json().status).toBe('client_paid');
    } finally {
      vi.useRealTimers();
    }
  });

  it('chưa ký hợp đồng → không có tiến độ', async () => {
    const app = await testApp();
    const { project } = await (await import('./helpers.js')).setupEstimate(app);
    const r = await app.inject({ url: `/v1/projects/${project.id}/progress`, headers: THO });
    expect(r.statusCode).toBe(409);
  });
});
