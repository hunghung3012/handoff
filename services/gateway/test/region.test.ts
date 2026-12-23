import { describe, expect, it } from 'vitest';
import { regionOf } from '../src/shared/region.js';
import { KHACH, THO, post, setupEstimate, setupProject, testApp } from './helpers.js';

describe('B1 [2.1]: đuôi địa chỉ', () => {
  it.each([
    ['Hà Nội', 'ha-noi'], ['Ha Noi', 'ha-noi'], ['Hanoi', 'ha-noi'],
    ['TP. Hà Nội', 'ha-noi'], ['P. Dịch Vọng, Cầu Giấy, TP Hà Nội 100000', 'ha-noi'],
    ['12 Đà Nẵng, Hà Nội, 10000, Việt Nam', 'ha-noi'], ['Thanh Xuân Thành phố Hà Nội', 'ha-noi'],
    ['Đà Nẵng', 'da-nang'], ['Da Nang', 'da-nang'], ['Thành phố Đà Nẵng', 'da-nang'],
    ['12 Hà Nội, Hải Châu, Đà Nẵng, Việt Nam', 'da-nang'],
    ['Sài Gòn', 'ho-chi-minh'], ['Saigon', 'ho-chi-minh'], ['TP.HCM', 'ho-chi-minh'],
    ['TPHCM', 'ho-chi-minh'], ['Bến Nghé, TP. HCM 700000', 'ho-chi-minh'],
    ['Quận 1, Hồ Chí Minh City, Vietnam', 'ho-chi-minh'], ['TP Hồ Chí Minh, 70000', 'ho-chi-minh'],
    ['1 LÊ LỢI TPHCM', 'ho-chi-minh'], ['TP.HCM, Quận 3', 'ho-chi-minh'],
    ['Hà Nội, Huế', 'da-nang'], ['Đường Hà Nội', 'da-nang'], ['Bình Dương', 'da-nang'],
    ['5 Hồ Chí Minh, Đà Lạt, Lâm Đồng', 'da-nang'], ['phố Hà Nội, P.1, Quận 2', 'da-nang'],
    ['123 Hà Nộix', 'da-nang'], ['', 'da-nang'],
  ])('%s → %s', (address, region) => expect(regionOf(address)).toBe(region));
});

describe('B1 [2.2]: nguồn khu vực giá', () => {
  it('nhận diện trước hồ sơ, cho đổi tay và tự động, không đổi dự toán đã lưu', async () => {
    const app = await testApp();
    await app.inject({ method: 'PUT', url: '/v1/me/profile', headers: THO,
      payload: { displayName: 'Thợ', priceRegion: 'ha-noi' } });
    const { project, estimate } = await setupEstimate(app);
    const url = '/v1/projects/' + project.id;
    const patch = (payload: object) => app.inject({ method: 'PATCH', url, headers: THO, payload });
    const read = async () => (await app.inject({ url: '/v1/estimates/' + estimate.id, headers: THO })).json();
    const before = await read();
    expect(before.result.region).toBe('ha-noi');
    expect((await patch({ address: 'Da Nang' })).json()).toMatchObject({ regionSource: 'address', region: 'da-nang' });
    expect((await patch({ region: 'ha-noi' })).json()).toMatchObject({ regionSource: 'manual', region: 'ha-noi' });
    expect((await patch({ address: 'TP.HCM' })).json().region).toBe('ha-noi');
    expect((await patch({ regionSource: 'address' })).json()).toMatchObject({ regionSource: 'address', region: 'ho-chi-minh' });
    expect((await patch({ region: 'sai' })).statusCode).toBe(400);
    expect((await patch({ region: 'da-nang', regionSource: 'address' })).statusCode).toBe(400);
    expect(await read()).toEqual(before);
  });

  it('chỉ chủ dự án tra được danh mục, không ghi đè vùng qua query', async () => {
    const app = await testApp({ python: {
      catalogWorkItems: async (query) => ({ filters: Object.fromEntries(new URLSearchParams(query)), items: [{ unit_price: 789 }] }),
      catalogWorkItem: async (region, code) => ({ region, code, resources: [{ category_id: 'gach', price_basis: 'estimated' }] }),
    } });
    const { client } = await setupProject(app);
    const created = await post(app, '/v1/projects', THO, { clientId: client.id, name: 'P', address: 'TP.HCM' });
    expect(created.json().project).toMatchObject({ region: 'ho-chi-minh', regionSource: 'address' });
    const url = '/v1/projects/' + created.json().project.id + '/catalog/work-items';
    const filters = { q: 'ốp tường', common: 'false', offset: '0', limit: '20', kind: 'new', group: 'op' };
    const r = await app.inject({ url, query: { ...filters, region: 'ha-noi' }, headers: THO });
    expect(r.json()).toEqual({ filters: { ...filters, region: 'ho-chi-minh' }, items: [{ unitPrice: 789 }] });
    expect((await app.inject({ url: url + '/AK.51280', headers: THO })).json()).toEqual({
      region: 'ho-chi-minh', code: 'AK.51280', resources: [{ categoryId: 'gach', priceBasis: 'estimated' }],
    });
    for (const path of [url, url + '/AK.51280']) {
      expect((await app.inject({ url: path, headers: KHACH })).statusCode).toBe(403);
      expect((await app.inject({ url: path, headers: { 'x-dev-user': 'tho2:contractor' } })).statusCode).toBe(404);
    }
    expect((await app.inject({ url: url + '?limit=101', headers: THO })).statusCode).toBe(400);
  });
});
