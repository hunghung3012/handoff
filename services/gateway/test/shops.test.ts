import { describe, expect, it } from 'vitest';
import { createSerperShopSearch, toShopHit } from '../src/shops/serper.js';
import { createCachedShopSearch, distanceKm, normalizeHours, type ShopHit, type ShopSearchProvider } from '../src/shops/index.js';
import { AppError } from '../src/shared/errors.js';
import { KHACH, THO, testApp } from './helpers.js';

/** Rút gọn từ 1 phản hồi thật của Serper /maps (2026-12). */
const SERPER_PLACE = {
  position: 1,
  title: 'Cửa Hàng vật tư Điện Lạnh Store',
  address: '15 Đ. số 1, KP2, Linh Xuân, Hồ Chí Minh, Việt Nam',
  latitude: 10.8752596,
  longitude: 106.7648717,
  rating: 4.9,
  ratingCount: 20,
  type: 'Cửa hàng đồ gia dụng',
  phoneNumber: '+84 939 864 621',
  openingHours: { 'Thứ Hai': 'Mở cửa cả ngày', 'Chủ Nhật': 'Mở cửa cả ngày' },
  thumbnailUrl: 'https://lh3.googleusercontent.com/x',
  cid: '13985252965148523091',
  placeId: 'ChIJP4jzsHnZdDERU_qniXmZFcI',
};

const OPTS = { apiKey: 'k-test', country: 'vn', language: 'vi', zoom: 14 };

function fakeFetch(body: unknown, status = 200) {
  const calls: { url: string; init: RequestInit }[] = [];
  const fn = (async (url: string, init: RequestInit) => {
    calls.push({ url, init });
    return new Response(JSON.stringify(body), { status });
  }) as unknown as typeof fetch;
  return { fn, calls };
}

const shop = (id: string, lat: number, lng: number, extra: Partial<ShopHit> = {}): ShopHit => ({
  id, cid: null, name: `Cửa hàng ${id}`, address: `Địa chỉ ${id}`, lat, lng, rating: 4.5, ratingCount: 10,
  phone: null, website: null, category: null, openingHours: null, thumbnailUrl: null, ...extra,
});

describe('C7 Serper → ShopHit', () => {
  it('đổi đủ trường, cửa hàng nhỏ thiếu SĐT / giờ / sao → null, thiếu toạ độ hoặc tên → bỏ', () => {
    expect(toShopHit(SERPER_PLACE)).toEqual({
      id: 'ChIJP4jzsHnZdDERU_qniXmZFcI', cid: '13985252965148523091', name: 'Cửa Hàng vật tư Điện Lạnh Store',
      address: '15 Đ. số 1, KP2, Linh Xuân, Hồ Chí Minh, Việt Nam', lat: 10.8752596, lng: 106.7648717,
      rating: 4.9, ratingCount: 20, phone: '+84 939 864 621', website: null, category: 'Cửa hàng đồ gia dụng',
      openingHours: { 'Thứ Hai': 'Mở cửa cả ngày', 'Chủ Nhật': 'Mở cửa cả ngày' }, thumbnailUrl: 'https://lh3.googleusercontent.com/x',
    });
    expect(toShopHit({ title: 'VLXD Hà', latitude: 10.8, longitude: 106.7, cid: '42' })).toMatchObject({
      id: 'cid:42', cid: '42', rating: null, ratingCount: 0, phone: null, openingHours: null, address: '',
    });
    expect(toShopHit({ title: 'X', latitude: 10.8 })).toBeNull();
    expect(toShopHit({ latitude: 10.8, longitude: 106.7 })).toBeNull();
  });

  it('gọi /maps với ll=@lat,lng,zoom, gl/hl, key ở header; lỗi HTTP → thông điệp rõ, không lộ key', async () => {
    const { fn, calls } = fakeFetch({ places: [SERPER_PLACE, { title: 'không toạ độ' }] });
    const hits = await createSerperShopSearch(OPTS, fn).nearby('cửa hàng vật tư', { lat: 10.85, lng: 106.77 });
    expect(hits.map((h) => h.id)).toEqual(['ChIJP4jzsHnZdDERU_qniXmZFcI']);
    expect(calls[0]!.url).toBe('https://google.serper.dev/maps');
    expect(new Headers(calls[0]!.init.headers).get('x-api-key')).toBe('k-test');
    expect(JSON.parse(calls[0]!.init.body as string)).toEqual({ q: 'cửa hàng vật tư', ll: '@10.85,106.77,14z', gl: 'vn', hl: 'vi' });

    const denied = createSerperShopSearch(OPTS, fakeFetch({ message: 'Unauthorized.' }, 403).fn).nearby('x', { lat: 0, lng: 0 });
    await expect(denied).rejects.toMatchObject({ code: 'UPSTREAM_ERROR', message: expect.stringContaining('SERPER_API_KEY') });
    await expect(denied).rejects.not.toMatchObject({ message: expect.stringContaining('k-test') });
    const credits = createSerperShopSearch(OPTS, fakeFetch({ message: 'Not enough credits' }, 400).fn).nearby('x', { lat: 0, lng: 0 });
    await expect(credits).rejects.toMatchObject({ code: 'UPSTREAM_ERROR', message: 'Serper trả 400: Not enough credits' });
  });
});

describe('C7 cache + khoảng cách', () => {
  it('cùng từ khoá (khác hoa thường / khoảng trắng), lệch vài trăm mét → trúng cache; ô khác, hết hạn → gọi lại; lỗi không cache', async () => {
    let calls = 0;
    let fail = false;
    let t = 0;
    const inner: ShopSearchProvider = {
      name: 'fake',
      nearby: async () => {
        calls++;
        if (fail) throw new AppError('UPSTREAM_ERROR', 'down');
        return [shop('a', 10.85, 106.77)];
      },
    };
    const c = createCachedShopSearch(inner, { ttlMs: 1000, maxEntries: 10, now: () => t });
    await c.nearby('Sơn', { lat: 10.8512, lng: 106.7711 });
    await c.nearby(' sơn ', { lat: 10.8538, lng: 106.7689 });
    expect(calls).toBe(1);
    await c.nearby('sơn', { lat: 10.87, lng: 106.77 });
    expect(calls).toBe(2);
    t = 1001;
    await c.nearby('sơn', { lat: 10.85, lng: 106.77 });
    expect(calls).toBe(3);
    fail = true;
    await expect(c.nearby('gạch', { lat: 10.85, lng: 106.77 })).rejects.toThrow('down');
    fail = false;
    await expect(c.nearby('gạch', { lat: 10.85, lng: 106.77 })).resolves.toHaveLength(1);
    expect(calls).toBe(5);
  });

  it('haversine: Hà Nội → TP.HCM ≈ 1.140 km, cùng điểm = 0', () => {
    expect(distanceKm({ lat: 21.0285, lng: 105.8542 }, { lat: 10.7769, lng: 106.7009 })).toBeCloseTo(1140, -1);
    expect(distanceKm({ lat: 10.85, lng: 106.77 }, { lat: 10.85, lng: 106.77 })).toBe(0);
  });
});

type SearchArgs = { lat: number; lng: number; keywords?: string[]; extra?: string[] };
/** GET /v1/shops/search: keywords phân cách dấu phẩy, mỗi từ gõ thêm 1 tham số extra. */
function search(app: { inject: (o: object) => any }, a: SearchArgs, headers: Record<string, string> = THO) {
  const p = new URLSearchParams({ lat: String(a.lat), lng: String(a.lng) });
  if (a.keywords) p.set('keywords', a.keywords.join(','));
  for (const x of a.extra ?? []) p.append('extra', x);
  return app.inject({ url: `/v1/shops/search?${p}`, headers });
}

describe('C7 API /v1/shops', () => {
  const CENTER = { lat: 10.85, lng: 106.77 };
  /** Giả Serper: Google xếp cửa hàng xa (nổi tiếng) lên đầu; "gạch" và "VLXD" cùng trả cửa hàng "chung". */
  const fakeShops = (opts: { failOn?: string[] } = {}): ShopSearchProvider & { queries: string[] } => {
    const queries: string[] = [];
    return {
      name: 'fake',
      queries,
      nearby: async (q) => {
        queries.push(q);
        if (opts.failOn?.some((f) => q.includes(f))) throw new AppError('UPSTREAM_ERROR', `Serper trả 500 cho ${q}`);
        if (q.includes('gạch')) return [shop('xa', 10.95, 106.77), shop('chung', 10.86, 106.77)];
        return [shop('chung', 10.86, 106.77), shop('gan', 10.851, 106.77)];
      },
    };
  };

  it('danh sách từ khoá từ data/shop-search/keywords.json: chỉ thợ', async () => {
    const app = await testApp();
    const r = await app.inject({ url: '/v1/shops/keywords', headers: THO });
    expect(r.statusCode).toBe(200);
    expect(r.json().items.length).toBeGreaterThanOrEqual(10);
    expect(r.json().items[0]).toEqual({ id: 'vlxd', label: 'Vật liệu xây dựng', query: 'cửa hàng vật liệu xây dựng', default: true });
    // Mặc định chỉ tick 3 từ khoá phổ biến (mỗi từ = 1 lượt Serper).
    expect(r.json().items.filter((k: any) => k.default).map((k: any) => k.id)).toEqual(['vlxd', 'gach', 'son']);
    expect((await app.inject({ url: '/v1/shops/keywords', headers: KHACH })).statusCode).toBe(403);
  });

  it('gộp trùng giữa từ khoá, tự tính km từ đúng tâm và sắp gần → xa (không theo thứ tự Google)', async () => {
    const shops = fakeShops();
    const app = await testApp({ shops });
    const r = await search(app, { ...CENTER, keywords: ['vlxd', 'gach'], extra: ['  Cửa hàng VẬT LIỆU xây dựng ', 'gỗ công nghiệp'] });
    expect(r.statusCode).toBe(200);
    const body = r.json();
    // Câu gõ thêm trùng câu của "vlxd" (khác hoa thường / khoảng trắng) → chỉ gọi 1 lần.
    expect(shops.queries.sort()).toEqual(['cửa hàng gạch ốp lát', 'cửa hàng vật liệu xây dựng', 'gỗ công nghiệp'].sort());
    expect(body.items.map((x: any) => x.id)).toEqual(['gan', 'chung', 'xa']);
    expect(body.items[0].distanceKm).toBeCloseTo(0.11, 2);
    expect(body.items[2].distanceKm).toBeCloseTo(11.12, 1);
    expect(body.items[1].matched.sort()).toEqual(['Cửa hàng VẬT LIỆU xây dựng', 'Gạch ốp lát', 'Vật liệu xây dựng', 'gỗ công nghiệp'].sort());
    expect(body).toMatchObject({ provider: 'fake', center: CENTER, radiusKm: 15, truncated: 0, failed: [] });
  });

  it('bỏ tiệm ngoài SHOP_SEARCH_RADIUS_KM, giữ tối đa SHOP_SEARCH_MAX_RESULTS tiệm gần nhất', async () => {
    const near = await testApp({ shops: fakeShops(), env: { SHOP_SEARCH_RADIUS_KM: '5' } });
    const r = await search(near, { ...CENTER, keywords: ['vlxd', 'gach'] });
    expect(r.json()).toMatchObject({ radiusKm: 5, truncated: 0 });
    expect(r.json().items.map((x: any) => x.id)).toEqual(['gan', 'chung']);
    const few = await testApp({ shops: fakeShops(), env: { SHOP_SEARCH_MAX_RESULTS: '1' } });
    const f = await search(few, { ...CENTER, keywords: ['vlxd', 'gach'] });
    expect(f.json().items.map((x: any) => x.id)).toEqual(['gan']);
    expect(f.json().truncated).toBe(2);
  });

  it('1 từ khoá lỗi → vẫn trả phần còn lại + danh sách lỗi; tất cả lỗi → báo lỗi', async () => {
    const app = await testApp({ shops: fakeShops({ failOn: ['gạch'] }) });
    const part = await search(app, { ...CENTER, keywords: ['vlxd', 'gach'] });
    expect(part.statusCode).toBe(200);
    expect(part.json().items.map((x: any) => x.id)).toEqual(['gan', 'chung']);
    expect(part.json().failed).toEqual([{ query: 'cửa hàng gạch ốp lát', labels: ['Gạch ốp lát'], message: expect.stringContaining('500') }]);
    const all = await search(app, { ...CENTER, keywords: ['gach'] });
    expect(all.json().error).toMatchObject({ code: 'UPSTREAM_ERROR', message: expect.stringContaining('500') });
  });

  it('kiểm đầu vào: không từ khoá, id lạ, toạ độ sai → 400; khách → 403; chưa có SERPER_API_KEY → báo rõ', async () => {
    const app = await testApp({ shops: fakeShops() });
    const post = (payload: SearchArgs, headers = THO) => search(app, payload, headers);
    expect((await post({ ...CENTER })).statusCode).toBe(400);
    const unknown = await post({ ...CENTER, keywords: ['khong-co'] });
    expect(unknown.statusCode).toBe(400);
    expect(unknown.json().error.message).toContain('khong-co');
    expect((await post({ lat: 91, lng: 0, keywords: ['vlxd'] })).statusCode).toBe(400);
    expect((await post({ ...CENTER, extra: ['a'] })).statusCode).toBe(400);
    expect((await post({ ...CENTER, keywords: ['vlxd'] }, KHACH)).statusCode).toBe(403);

    const bare = await testApp();
    const r = await search(bare, { ...CENTER, keywords: ['vlxd'] });
    expect(r.json().error.message).toContain('SERPER_API_KEY');
  });

  it('vượt SHOP_SEARCH_RATE_PER_MIN → 429', async () => {
    const app = await testApp({ shops: fakeShops(), env: { SHOP_SEARCH_RATE_PER_MIN: '1' } });
    const post = () => search(app, { ...CENTER, keywords: ['vlxd'] });
    expect((await post()).statusCode).toBe(200);
    expect((await post()).statusCode).toBe(429);
  });
});

describe('C7 đại lý đã lưu /v1/me/saved-shops', () => {
  const HIT = {
    placeKey: 'ChIJP4jzsHnZdDERU_qniXmZFcI', cid: '13985252965148523091', name: 'Trung tâm pha màu Hùng Phát',
    address: '15 Đ. số 1, Linh Xuân', lat: 10.8752596, lng: 106.7648717, phone: '+84 939 864 621',
    category: 'Cửa hàng sơn', rating: 4.9, ratingCount: 20,
  };

  it('lưu bản chụp (201), lưu lại cùng cửa hàng → cập nhật, giữ id + ghi chú (200); thợ khác không thấy', async () => {
    const app = await testApp();
    const a = await app.inject({ method: 'POST', url: '/v1/me/saved-shops', headers: THO, payload: { ...HIT, note: 'anh Hùng, CK 5%' } });
    expect(a.statusCode).toBe(201);
    expect(a.json()).toMatchObject({ ...HIT, provider: 'serper', contractorId: 'tho1', note: 'anh Hùng, CK 5%' });
    const again = await app.inject({ method: 'POST', url: '/v1/me/saved-shops', headers: THO, payload: { ...HIT, rating: 4.8, ratingCount: 25, phone: '' } });
    expect(again.statusCode).toBe(200);
    expect(again.json()).toMatchObject({ id: a.json().id, rating: 4.8, ratingCount: 25, note: 'anh Hùng, CK 5%' });
    expect(again.json().phone).toBeUndefined();

    const other = await app.inject({ method: 'POST', url: '/v1/me/saved-shops', headers: THO, payload: { ...HIT, placeKey: 'cid:42', cid: '42', name: 'VLXD Hà' } });
    const list = (await app.inject({ url: '/v1/me/saved-shops', headers: THO })).json().items;
    expect(list.map((x: any) => x.id)).toEqual([other.json().id, a.json().id]);
    const tho2 = { 'x-dev-user': 'tho2:contractor' };
    expect((await app.inject({ url: '/v1/me/saved-shops', headers: tho2 })).json().items).toEqual([]);
    expect((await app.inject({ url: '/v1/me/saved-shops', headers: KHACH })).statusCode).toBe(403);
  });

  it('sửa ghi chú, xoá; của thợ khác → 404; dữ liệu sai → 400', async () => {
    const app = await testApp();
    const a = (await app.inject({ method: 'POST', url: '/v1/me/saved-shops', headers: THO, payload: HIT })).json();
    const tho2 = { 'x-dev-user': 'tho2:contractor' };
    expect((await app.inject({ method: 'PATCH', url: `/v1/me/saved-shops/${a.id}`, headers: tho2, payload: { note: 'x' } })).statusCode).toBe(404);
    const p = await app.inject({ method: 'PATCH', url: `/v1/me/saved-shops/${a.id}`, headers: THO, payload: { note: 'giao hàng miễn phí' } });
    expect(p.json().note).toBe('giao hàng miễn phí');
    expect((await app.inject({ method: 'DELETE', url: `/v1/me/saved-shops/${a.id}`, headers: tho2 })).statusCode).toBe(404);
    expect((await app.inject({ method: 'DELETE', url: `/v1/me/saved-shops/${a.id}`, headers: THO })).statusCode).toBe(204);
    expect((await app.inject({ url: '/v1/me/saved-shops', headers: THO })).json().items).toEqual([]);
    for (const bad of [{ ...HIT, lat: 91 }, { ...HIT, name: '' }, { ...HIT, cid: 'abc' }, { ...HIT, rating: 6 }]) {
      expect((await app.inject({ method: 'POST', url: '/v1/me/saved-shops', headers: THO, payload: bad })).statusCode).toBe(400);
    }
  });
});

describe('C7 chuẩn hoá giờ mở cửa (giờ VN)', () => {
  // Serper: thứ tự lộn xộn, bắt đầu từ Thứ Sáu.
  const RAW = {
    'Thứ Sáu': '06:00–17:00', 'Thứ Bảy': '06:00–17:00', 'Chủ Nhật': 'Đóng cửa', 'Thứ Hai': '06:00–17:00',
    'Thứ Ba': 'Mở cửa cả ngày', 'Thứ Tư': '07:00–11:30, 13:30–17:00', 'Thứ Năm': '18:00–02:00',
  };
  /** Giờ VN → Date (UTC = VN − 7). 2026-12-18 là Thứ 6. */
  const vn = (iso: string) => new Date(`${iso}+07:00`);

  it('7 ngày đúng thứ tự Thứ 2 → Chủ nhật, đánh dấu hôm nay theo giờ VN (không theo múi giờ máy)', () => {
    const h = normalizeHours(RAW, vn('2026-12-18T10:00:00'));
    expect(h.weeklyHours!.map((d) => d.day)).toEqual(['Thứ 2', 'Thứ 3', 'Thứ 4', 'Thứ 5', 'Thứ 6', 'Thứ 7', 'Chủ nhật']);
    expect(h.weeklyHours!.map((d) => d.hours)).toEqual([
      '06:00–17:00', 'Mở cửa cả ngày', '07:00–11:30, 13:30–17:00', '18:00–02:00', '06:00–17:00', '06:00–17:00', 'Đóng cửa',
    ]);
    expect(h.weeklyHours!.filter((d) => d.isToday).map((d) => d.day)).toEqual(['Thứ 6']);
    expect(h).toMatchObject({ openNow: true, todayHours: '06:00–17:00' });
    // 23:30 UTC Thứ 5 = 06:30 Thứ 6 ở VN.
    expect(normalizeHours(RAW, new Date('2026-12-17T23:30:00Z'))).toMatchObject({ todayHours: '06:00–17:00', openNow: true });
  });

  it('đang mở / đã đóng: ngoài giờ, nghỉ trưa, cả ngày, đóng cửa, ca qua nửa đêm', () => {
    expect(normalizeHours(RAW, vn('2026-12-18T17:00:00')).openNow).toBe(false); // đúng giờ đóng
    expect(normalizeHours(RAW, vn('2026-12-18T05:59:00')).openNow).toBe(false);
    expect(normalizeHours(RAW, vn('2026-12-16T12:00:00')).openNow).toBe(false); // Thứ 4 nghỉ trưa
    expect(normalizeHours(RAW, vn('2026-12-16T14:00:00')).openNow).toBe(true);
    expect(normalizeHours(RAW, vn('2026-12-15T03:00:00')).openNow).toBe(true); // Thứ 3 cả ngày
    expect(normalizeHours(RAW, vn('2026-12-20T10:00:00'))).toMatchObject({ openNow: false, todayHours: 'Đóng cửa' }); // CN
    expect(normalizeHours(RAW, vn('2026-12-17T23:00:00')).openNow).toBe(true); // Thứ 5 18:00–02:00
    expect(normalizeHours(RAW, vn('2026-12-18T01:30:00')).openNow).toBe(true); // còn ca đêm Thứ 5
  });

  it('không có giờ → null hết; thiếu ngày → hours null; tiếng Anh / chữ lạ → openNow null', () => {
    expect(normalizeHours(null)).toEqual({ openNow: null, todayHours: null, weeklyHours: null });
    expect(normalizeHours({})).toEqual({ openNow: null, todayHours: null, weeklyHours: null });
    const en = normalizeHours({ Friday: 'Open 24 hours', Monday: 'Closed' }, vn('2026-12-18T10:00:00'));
    expect(en).toMatchObject({ openNow: true, todayHours: 'Open 24 hours' });
    expect(en.weeklyHours![1]).toEqual({ day: 'Thứ 3', hours: null, isToday: false });
    expect(normalizeHours({ 'Thứ Sáu': 'Theo lịch hẹn' }, vn('2026-12-18T10:00:00')).openNow).toBeNull();
  });

  it('API trả openNow / todayHours / weeklyHours cho kết quả tìm và đại lý đã lưu', async () => {
    const shops: ShopSearchProvider = { name: 'fake', nearby: async () => [shop('a', 10.86, 106.77, { openingHours: RAW })] };
    const app = await testApp({ shops });
    const item = (await search(app, { lat: 10.85, lng: 106.77, keywords: ['vlxd'] })).json().items[0];
    expect(item.weeklyHours).toHaveLength(7);
    expect(typeof item.openNow).toBe('boolean');
    const saved = await app.inject({
      method: 'POST', url: '/v1/me/saved-shops', headers: THO,
      payload: { placeKey: 'a', name: 'A', lat: 10.86, lng: 106.77, openingHours: RAW },
    });
    expect(saved.json().weeklyHours).toHaveLength(7);
    expect((await app.inject({ url: '/v1/me/saved-shops', headers: THO })).json().items[0].openingHours).toEqual(RAW);
    const plain = await app.inject({ method: 'POST', url: '/v1/me/saved-shops', headers: THO, payload: { placeKey: 'b', name: 'B', lat: 10.86, lng: 106.77 } });
    expect(plain.json()).toMatchObject({ openNow: null, todayHours: null, weeklyHours: null });
  });
});
