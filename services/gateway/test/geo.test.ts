import { describe, expect, it } from 'vitest';
import { createCachedProvider } from '../src/geo/cached.js';
import { createMapboxProvider } from '../src/geo/mapbox.js';
import { createNominatimProvider } from '../src/geo/nominatim.js';
import type { GeoProvider } from '../src/geo/index.js';
import { createRateLimiter } from '../src/shared/rate-limit.js';
import { KHACH, THO, setupProject, testApp } from './helpers.js';

const OPTS = { country: 'vn', language: 'vi' };
const PLACE = { lat: 21.0362, lng: 105.7906, addressText: '144 Xuân Thuỷ, Cầu Giấy', placeId: 'address.1', provider: 'mapbox', source: 'search' };

/** fetch giả ghi lại URL đã gọi và trả `body`. */
function fakeFetch(body: unknown, status = 200) {
  const calls: { url: URL; headers: Headers }[] = [];
  const fn = (async (url: URL, init?: RequestInit) => {
    calls.push({ url: new URL(url), headers: new Headers(init?.headers) });
    return new Response(JSON.stringify(body), { status });
  }) as unknown as typeof fetch;
  return { fn, calls };
}

describe('module bản đồ: API /v1/geo', () => {
  it('dò ngược / tìm địa chỉ (thợ và khách), toạ độ sai → 400, thiếu lng → 400', async () => {
    const app = await testApp();
    const r = await app.inject({ url: '/v1/geo/reverse?lat=21.0362&lng=105.7906', headers: THO });
    expect(r.json()).toMatchObject({ provider: 'fake', place: { lat: 21.0362, addressText: expect.stringContaining('Cầu Giấy') } });
    const s = await app.inject({ url: `/v1/geo/search?q=${encodeURIComponent('Xuân Thuỷ')}&lat=21&lng=105`, headers: KHACH });
    expect(s.json().items[0]).toMatchObject({ addressText: expect.stringContaining('Xuân Thuỷ'), placeId: 'fake:1' });
    expect((await app.inject({ url: '/v1/geo/reverse?lat=91&lng=0', headers: THO })).statusCode).toBe(400);
    expect((await app.inject({ url: '/v1/geo/search?q=abc&lat=21', headers: THO })).statusCode).toBe(400);
    expect((await app.inject({ url: '/v1/geo/reverse?lat=21&lng=105' })).statusCode).toBe(401);
  });

  it('vượt GEO_RATE_PER_MIN → 429 RATE_LIMITED', async () => {
    const app = await testApp({ env: { GEO_RATE_PER_MIN: '2' } });
    const call = () => app.inject({ url: '/v1/geo/reverse?lat=21&lng=105', headers: THO });
    expect((await call()).statusCode).toBe(200);
    expect((await call()).statusCode).toBe(200);
    const third = await call();
    expect(third.statusCode).toBe(429);
    expect(third.json().error.code).toBe('RATE_LIMITED');
    // Người khác không bị ảnh hưởng.
    expect((await app.inject({ url: '/v1/geo/reverse?lat=21&lng=105', headers: KHACH })).statusCode).toBe(200);
  });
});

describe('kiểu địa điểm dùng chung (place)', () => {
  it('dự án: tạo có location, sửa location, location sai → 400, khách thấy location', async () => {
    const app = await testApp();
    const c = await app.inject({ method: 'POST', url: '/v1/clients', headers: THO, payload: { name: 'B', phone: '0987654321' } });
    const created = await app.inject({
      method: 'POST', url: '/v1/projects', headers: THO,
      payload: { clientId: c.json().id, name: 'P', address: '144 Xuân Thuỷ', location: PLACE },
    });
    expect(created.json().project.location).toEqual(PLACE);
    const bad = await app.inject({
      method: 'POST', url: '/v1/projects', headers: THO,
      payload: { clientId: c.json().id, name: 'Q', address: 'x', location: { lat: 21, addressText: 'x' } },
    });
    expect(bad.statusCode).toBe(400);

    const { project } = await setupProject(app);
    const upd = await app.inject({
      method: 'PATCH', url: `/v1/projects/${project.id}`, headers: THO,
      payload: { address: 'Ngõ 1 Cầu Giấy', location: { lat: 21.03, lng: 105.8, addressText: 'Ngõ 1 Cầu Giấy' } },
    });
    expect(upd.json()).toMatchObject({ address: 'Ngõ 1 Cầu Giấy', location: { lat: 21.03, lng: 105.8, source: 'map' } });
    expect(upd.json().location).not.toHaveProperty('placeId');
    expect((await app.inject({ url: `/v1/projects/${project.id}`, headers: KHACH })).json().location).toMatchObject({ lat: 21.03 });
    expect((await app.inject({ method: 'PATCH', url: `/v1/projects/${project.id}`, headers: KHACH, payload: { name: 'x' } })).statusCode).toBe(403);
  });

  it('hồ sơ thợ: lưu vị trí văn phòng, khách của dự án xem được', async () => {
    const app = await testApp();
    const office = { lat: 21.0285, lng: 105.8542, addressText: 'Hoàn Kiếm, Hà Nội', source: 'gps' };
    const put = await app.inject({ method: 'PUT', url: '/v1/me/profile', headers: THO, payload: { displayName: 'Đội A', officeLocation: office } });
    expect(put.json().officeLocation).toEqual(office);
    const { project } = await setupProject(app);
    expect((await app.inject({ url: `/v1/projects/${project.id}/contractor`, headers: KHACH })).json().officeLocation).toEqual(office);
  });
});

describe('GeoProvider', () => {
  it('Mapbox: gọi v6 với country/language/proximity/limit, trả placeId, giữ đúng điểm khi dò ngược', async () => {
    const feature = { geometry: { coordinates: [105.8, 21.0] }, properties: { full_address: 'Đại Cồ Việt, Hà Nội', mapbox_id: 'address.9' } };
    const { fn, calls } = fakeFetch({ features: [feature] });
    const g = createMapboxProvider('pk.test', OPTS, fn);
    expect(await g.search('Đại Cồ Việt', { near: { lat: 21.03, lng: 105.85 }, limit: 3 })).toEqual([
      { lat: 21.0, lng: 105.8, addressText: 'Đại Cồ Việt, Hà Nội', placeId: 'address.9', provider: 'mapbox' },
    ]);
    const u = calls[0]!.url;
    expect(u.pathname).toBe('/search/geocode/v6/forward');
    expect(Object.fromEntries(u.searchParams)).toMatchObject({ q: 'Đại Cồ Việt', country: 'vn', language: 'vi', limit: '3', proximity: '105.85,21.03', access_token: 'pk.test' });
    expect(await g.reverse({ lat: 21.001, lng: 105.801 })).toMatchObject({ lat: 21.001, lng: 105.801, addressText: 'Đại Cồ Việt, Hà Nội' });
    expect(calls[1]!.url.pathname).toBe('/search/geocode/v6/reverse');
  });

  it('Mapbox: token bị từ chối → 502 có hướng dẫn; 429 → RATE_LIMITED', async () => {
    await expect(createMapboxProvider('pk.bad', OPTS, fakeFetch({}, 401).fn).reverse({ lat: 1, lng: 1 })).rejects.toMatchObject({ code: 'UPSTREAM_ERROR', message: expect.stringContaining('MAPBOX_TOKEN') });
    await expect(createMapboxProvider('pk.x', OPTS, fakeFetch({}, 429).fn).search('ab')).rejects.toMatchObject({ code: 'RATE_LIMITED' });
  });

  it('Nominatim: User-Agent riêng, countrycodes, xếp hàng ≥ khoảng cách tối thiểu', async () => {
    const { fn, calls } = fakeFetch({ display_name: 'Cầu Giấy', lat: '21', lon: '105', place_id: 7 });
    const g = createNominatimProvider('Handoff-test', OPTS, fn, 50);
    const t0 = Date.now();
    const [a] = await Promise.all([g.reverse({ lat: 21.1, lng: 105.1 }), g.reverse({ lat: 21.2, lng: 105.2 })]);
    expect(Date.now() - t0).toBeGreaterThanOrEqual(45);
    expect(a).toMatchObject({ lat: 21.1, addressText: 'Cầu Giấy', placeId: 'osm:7', provider: 'nominatim' });
    expect(calls.every((c) => c.headers.get('user-agent') === 'Handoff-test')).toBe(true);
    const s = fakeFetch([{ display_name: 'Xuân Thuỷ', lat: '21.03', lon: '105.79', place_id: 8 }]);
    const hits = await createNominatimProvider('Handoff-test', OPTS, s.fn, 0).search('Xuân Thuỷ', { near: { lat: 21, lng: 105 } });
    expect(hits).toEqual([{ lat: 21.03, lng: 105.79, addressText: 'Xuân Thuỷ', placeId: 'osm:8', provider: 'nominatim' }]);
    expect(Object.fromEntries(s.calls[0]!.url.searchParams)).toMatchObject({ countrycodes: 'vn', viewbox: '104.5,21.5,105.5,20.5' });
  });

  it('cache: trùng khoá không gọi lại, hết TTL gọi lại, lỗi không cache, giới hạn số mục', async () => {
    let t = 0;
    let n = 0;
    let fail = false;
    const inner: GeoProvider = {
      name: 'fake',
      reverse: async ({ lat, lng }) => {
        n++;
        if (fail) throw new Error('down');
        return { lat, lng, addressText: `#${n}` };
      },
      search: async () => (n++, []),
    };
    const g = createCachedProvider(inner, { ttlMs: 1000, maxEntries: 2, now: () => t });
    await g.reverse({ lat: 21.000001, lng: 105 });
    await g.reverse({ lat: 21.000002, lng: 105 }); // cùng ô ~1 m
    expect(n).toBe(1);
    t = 1500;
    await g.reverse({ lat: 21, lng: 105 });
    expect(n).toBe(2);
    fail = true;
    await expect(g.reverse({ lat: 22, lng: 105 })).rejects.toThrow('down');
    fail = false;
    await g.reverse({ lat: 22, lng: 105 });
    expect(n).toBe(4);
    await g.search('Ab', { near: { lat: 21.001, lng: 105.001 } });
    await g.search(' ab ', { near: { lat: 21.002, lng: 105.002 } });
    expect(n).toBe(5);
  });

  it('rate limiter: cửa sổ trượt theo khoá', () => {
    let t = 0;
    const l = createRateLimiter({ limit: 2, windowMs: 1000, now: () => t });
    l.hit('a');
    l.hit('a');
    expect(() => l.hit('a')).toThrow(/thử lại sau 1 giây/);
    l.hit('b');
    t = 1001;
    l.hit('a');
  });
});
