import { describe, expect, it } from 'vitest';
import { THO, KHACH, testApp } from './helpers.js';

describe('health + estimates', () => {
  it('health báo trạng thái từng service', async () => {
    const app = await testApp();
    const r = await app.inject({ url: '/health' });
    expect(r.json().services).toEqual({ estimator: 'ok', vision: 'down' });
  });

  it('lỗi request của Fastify giữ mã 4xx (không thành 500)', async () => {
    const app = await testApp();
    const r = await app.inject({ method: 'POST', url: '/v1/clients', headers: { ...THO, 'content-type': 'application/x-www-form-urlencoded' }, payload: 'a=1' });
    expect(r.statusCode).toBe(415);
    expect(r.json().error.code).toBe('VALIDATION_ERROR');
    const bad = await app.inject({ method: 'POST', url: '/v1/clients', headers: { ...THO, 'content-type': 'application/json' }, payload: '{hỏng' });
    expect(bad.statusCode).toBe(400);
  });

  it('chưa đăng nhập → 401', async () => {
    const app = await testApp();
    expect((await app.inject({ url: '/v1/projects' })).statusCode).toBe(401);
  });

  it('dự toán chuyển sang estimator, chỉ thợ được gọi', async () => {
    const app = await testApp();
    const body = { items: [{ room: 'P', surface: 'floor', work: 'tile', quantity: '10' }] };
    const ok = await app.inject({ method: 'POST', url: '/v1/estimates/calc', headers: THO, payload: body });
    expect(ok.json().totals.total.median).toBe(4848133);
    const no = await app.inject({ method: 'POST', url: '/v1/estimates/calc', headers: KHACH, payload: body });
    expect(no.statusCode).toBe(403);
  });
});
