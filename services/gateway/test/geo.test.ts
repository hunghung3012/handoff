import { describe, expect, it } from 'vitest';
import { createNominatimGeocoder } from '../src/geo/geocoder.js';
import { KHACH, THO, setupProject, testApp } from './helpers.js';

describe('địa chỉ dự án trên bản đồ', () => {
  it('dò ngược / tìm địa chỉ qua gateway (chỉ thợ), toạ độ sai → 400', async () => {
    const app = await testApp();
    const r = await app.inject({ url: '/v1/geo/reverse?lat=21.0362&lng=105.7906', headers: THO });
    expect(r.json()).toMatchObject({ provider: 'fake', place: { lat: 21.0362, address: expect.stringContaining('Cầu Giấy') } });
    const s = await app.inject({ url: `/v1/geo/search?q=${encodeURIComponent('Xuân Thuỷ')}`, headers: THO });
    expect(s.json().items[0].address).toContain('Xuân Thuỷ');
    expect((await app.inject({ url: '/v1/geo/reverse?lat=91&lng=0', headers: THO })).statusCode).toBe(400);
    expect((await app.inject({ url: '/v1/geo/reverse?lat=21&lng=105', headers: KHACH })).statusCode).toBe(403);
  });

  it('tạo dự án có toạ độ; sửa vị trí; thiếu lng → 400; khách thấy toạ độ', async () => {
    const app = await testApp();
    const c = await app.inject({ method: 'POST', url: '/v1/clients', headers: THO, payload: { name: 'B', phone: '0987654321' } });
    const created = await app.inject({
      method: 'POST', url: '/v1/projects', headers: THO,
      payload: { clientId: c.json().id, name: 'P', address: '144 Xuân Thuỷ', lat: 21.0362, lng: 105.7906, placeSource: 'gps' },
    });
    expect(created.json().project).toMatchObject({ lat: 21.0362, lng: 105.7906, placeSource: 'gps' });
    const half = await app.inject({ method: 'POST', url: '/v1/projects', headers: THO, payload: { clientId: c.json().id, name: 'Q', address: 'x', lat: 21 } });
    expect(half.statusCode).toBe(400);

    const { project } = await setupProject(app);
    const upd = await app.inject({ method: 'PATCH', url: `/v1/projects/${project.id}`, headers: THO, payload: { address: 'Ngõ 1 Cầu Giấy', lat: 21.03, lng: 105.8 } });
    expect(upd.json()).toMatchObject({ address: 'Ngõ 1 Cầu Giấy', lat: 21.03, lng: 105.8, placeSource: 'map' });
    expect((await app.inject({ url: `/v1/projects/${project.id}`, headers: KHACH })).json()).toMatchObject({ lat: 21.03 });
    expect((await app.inject({ method: 'PATCH', url: `/v1/projects/${project.id}`, headers: KHACH, payload: { name: 'x' } })).statusCode).toBe(403);
  });

  it('Nominatim: gửi User-Agent riêng, xếp hàng ≥ khoảng cách tối thiểu, có cache', async () => {
    const calls: { url: string; at: number; ua: string | null }[] = [];
    const fake = (async (url: string, init?: RequestInit) => {
      calls.push({ url, at: Date.now(), ua: new Headers(init?.headers).get('user-agent') });
      return new Response(JSON.stringify({ display_name: 'Cầu Giấy' }), { status: 200 });
    }) as typeof fetch;
    const g = createNominatimGeocoder('Handoff-test', fake, 50);
    await Promise.all([g.reverse(21.1, 105.1), g.reverse(21.2, 105.2)]);
    await g.reverse(21.1, 105.1); // cache, không gọi lại
    expect(calls).toHaveLength(2);
    expect(calls[1]!.at - calls[0]!.at).toBeGreaterThanOrEqual(45);
    expect(calls.every((c) => c.ua === 'Handoff-test')).toBe(true);
  });
});
