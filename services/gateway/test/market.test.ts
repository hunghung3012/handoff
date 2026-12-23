import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import type { MarketHit, MarketPriceProvider } from '../src/market/index.js';
import { createSerperShopping, parseVnd, toMarketHit } from '../src/market/serper-shopping.js';
import { KHACH, THO, post, testApp } from './helpers.js';

const SAMPLE = JSON.parse(readFileSync(new URL('./fixtures/serper-shopping.json', import.meta.url), 'utf8'));
const OPTS = { apiKey: 'k-test', country: 'vn', language: 'vi' };

function fakeFetch(body: unknown, status = 200) {
  const calls: { url: string; init: RequestInit }[] = [];
  const fn = (async (url: string, init: RequestInit) => {
    calls.push({ url, init });
    return new Response(JSON.stringify(body), { status });
  }) as unknown as typeof fetch;
  return { fn, calls };
}

const hit = (title: string, priceVnd: number, seller: string): MarketHit => ({ title, priceVnd, seller, imageUrl: null });
function fakeMarket(hits: MarketHit[]) {
  const calls: string[] = [];
  const market: MarketPriceProvider = { name: 'fake', search: async (q) => { calls.push(q); return hits; } };
  return { market, calls };
}

describe('C8 Serper Shopping', () => {
  it('đọc giá tiền Việt, bỏ món thiếu giá hoặc ngoại tệ', () => {
    expect(parseVnd('320.000 ₫')).toBe(320_000);
    expect(parseVnd('34.950 ₫')).toBe(34_950);
    expect(parseVnd('1.200.000,00 ₫')).toBe(1_200_000);
    expect(parseVnd('100.000 ₫ – 200.000 ₫')).toBe(100_000);
    expect(parseVnd('$12.00')).toBeNull();
    expect(toMarketHit({ title: 'X' })).toBeNull();
    expect(toMarketHit({ title: 'X', price: '1.000 ₫', imageUrl: 'data:image/png;base64,AAA' }))
      .toEqual({ title: 'X', priceVnd: 1000, seller: '', imageUrl: null });
  });

  it('đọc đủ mẫu thật; gửi đúng thân và key ở header', async () => {
    const { fn, calls } = fakeFetch(SAMPLE);
    const hits = await createSerperShopping(OPTS, fn).search('tấm nhựa PVC');
    expect(hits).toHaveLength(SAMPLE.shopping.length);
    expect(hits.every((h) => h.priceVnd > 0 && h.seller)).toBe(true);
    expect(calls).toHaveLength(1);
    expect(calls[0]!.url).toBe('https://google.serper.dev/shopping');
    expect(new Headers(calls[0]!.init.headers).get('x-api-key')).toBe('k-test');
    expect(JSON.parse(calls[0]!.init.body as string)).toEqual({ q: 'tấm nhựa PVC', gl: 'vn', hl: 'vi', num: 40 });
  });

  it('lỗi key, hết lượt → câu dễ hiểu, không lộ key', async () => {
    const run = (b: unknown, s: number) => createSerperShopping(OPTS, fakeFetch(b, s).fn).search('x');
    await expect(run({ message: 'Unauthorized.' }, 403)).rejects.toMatchObject({ code: 'UPSTREAM_ERROR', message: expect.stringContaining('SERPER_API_KEY') });
    await expect(run({ message: 'Not enough credits' }, 400)).rejects.toMatchObject({ message: 'Đã hết lượt tra giá thị trường (Serper)' });
    await expect(run({}, 429)).rejects.toMatchObject({ code: 'RATE_LIMITED' });
  });
});

describe('C8 /v1/market', () => {
  it('mỗi lần tìm gọi nguồn đúng 1 lần, kể cả cùng từ khoá; nhận ra sàn theo tên nơi bán', async () => {
    const { market, calls } = fakeMarket([
      hit('Tấm 1220x2440mm', 320_000, 'Trí Dũng'), hit('VD319', 105_000, 'shopee.vn'), hit('VD1', 1, 'Lazada Vietnam'),
      hit('VD2', 2000, 'Gạch Notiki'),
    ]);
    const app = await testApp({ market });
    const r = await post(app, '/v1/market/search', THO, { q: '  tấm   nhựa ' });
    expect(r.statusCode).toBe(200);
    expect(r.json()).toMatchObject({
      query: 'tấm nhựa', referenceRange: null,
      items: [
        { id: '1', priceVnd: 320_000, marketplace: null, soldBy: 'tấm', unitClear: true, pricePerM2: 107_500, unitPrices: { 'tấm': 320_000, m2: 107_500 } },
        { marketplace: 'shopee', unitClear: false, pricePerM2: null }, { marketplace: 'lazada' }, { marketplace: null },
      ],
    });
    await post(app, '/v1/market/search', THO, { q: 'tấm nhựa' });
    expect(calls).toEqual(['tấm nhựa', 'tấm nhựa']);
  });

  it('tìm gần đây: tối đa 10, trùng thì lên đầu, không có giá, riêng từng thợ', async () => {
    const app = await testApp({ market: fakeMarket([]).market, env: { MARKET_SEARCH_RATE_PER_MIN: '50' } });
    for (let i = 1; i <= 12; i++) await post(app, '/v1/market/search', THO, { q: `món ${i}` });
    await post(app, '/v1/market/search', THO, { q: 'MÓN 5' });
    const { items } = (await app.inject({ url: '/v1/market/recent', headers: THO })).json();
    expect(items.map((x: any) => x.query)).toEqual(['MÓN 5', ...[12, 11, 10, 9, 8, 7, 6, 4, 3].map((i) => `món ${i}`)]);
    expect(Object.keys(items[0]).sort()).toEqual(['query', 'searchedAt']);
    const other = await app.inject({ url: '/v1/market/recent', headers: { 'x-dev-user': 'tho2:contractor' } });
    expect(other.json().items).toEqual([]);
  });

  it('chỉ thợ; thiếu key, từ khoá ngắn, quá nhanh → lỗi rõ; lỗi thì không ghi tìm gần đây', async () => {
    const { market, calls } = fakeMarket([]);
    const app = await testApp({ market, env: { MARKET_SEARCH_RATE_PER_MIN: '1' } });
    expect((await post(app, '/v1/market/search', KHACH, { q: 'sơn' })).statusCode).toBe(403);
    expect((await post(app, '/v1/market/search', THO, { q: ' a ' })).statusCode).toBe(400);
    expect(calls).toEqual([]);
    await post(app, '/v1/market/search', THO, { q: 'sơn' });
    const fast = await post(app, '/v1/market/search', THO, { q: 'keo' });
    expect(fast.statusCode).toBe(429);
    expect(fast.json().error.message).toContain('Tra giá quá nhiều');
    expect((await app.inject({ url: '/v1/market/recent', headers: THO })).json().items).toHaveLength(1);
    const none = await post(await testApp(), '/v1/market/search', THO, { q: 'sơn' });
    expect(none.json().error.message).toContain('SERPER_API_KEY');
  });

  it('cấu hình: 4 nhóm phổ biến, nút Sàn chỉ có Shopee và Lazada', async () => {
    const app = await testApp();
    const c = (await app.inject({ url: '/v1/market/config', headers: THO })).json();
    expect(c.groups.map((g: any) => g.label)).toEqual(['Gạch', 'Sơn', 'Keo', 'Sàn gỗ']);
    expect(c.marketplaces.map((m: any) => m.label)).toEqual(['Shopee', 'Lazada']);
  });

  it('gợi ý nhóm vật liệu theo tên món', async () => {
    const want: [string, string][] = [
      ['Keo dán gạch Weber 25kg', 'keo-dan-gach'], ['Sơn lót ngoại thất Dulux 18L', 'son-lot-ngoai-that'], ['Sơn Dulux Nội Thất 18L', 'son-noi-that'],
      ['Bột bả Jotun 40kg', 'bot-ba-noi-that'], ['Gạch lát nền 60x60', 'gach-lat-nen'], ['Tấm ốp tường giả gạch men PVC', 'khac'], ['Sàn gỗ cốt đen 12mm', 'khac'], ['Đèn led âm trần 9W', 'den'],
    ];
    const app = await testApp({ market: fakeMarket(want.map(([t]) => hit(t, 100_000, 'A'))).market });
    const r = await post(app, '/v1/market/search', THO, { q: 'x y' });
    expect(r.json().items.map((x: any) => x.category)).toEqual(want.map(([, c]) => c));
  });

  it('lưu từ Thị trường → Của tôi, ghi nguồn market trong lịch sử giá', async () => {
    const app = await testApp();
    const r = await post(app, '/v1/me/materials', THO, { categoryId: 'gach-lat-nen', name: 'Gạch', unitPriceVnd: 185_000, via: 'market' });
    expect(r.statusCode).toBe(201);
    expect(r.json()).toMatchObject({ importedVia: 'market', priceSource: 'manual' });
    const d = (await app.inject({ url: `/v1/me/materials/${r.json().id}`, headers: THO })).json();
    expect(d.priceHistory).toMatchObject([{ via: 'market', unitPriceVnd: 185_000 }]);
  });
});
