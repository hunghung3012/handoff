import { describe, expect, it } from 'vitest';
import { KHACH, NGUOI_LA, THO, fakeJpeg, multipart, post, setupProject, testApp } from './helpers.js';

const THO2 = { 'x-dev-user': 'tho2:contractor' };

async function confirmedRoom(app: Awaited<ReturnType<typeof testApp>>) {
  const { project } = await setupProject(app);
  const roomId = project.rooms[0]!.id;
  const m = await post(app, `/v1/projects/${project.id}/rooms/${roomId}/measurements`, THO, { lengthM: '4', widthM: '3', heightM: '2.5' });
  await post(app, `/v1/measurements/${m.json().id}/confirm`, THO);
  return { project, roomId };
}

describe('C1: danh mục vật liệu', () => {
  it('nhóm + tìm sản phẩm qua estimator (chỉ thợ), chi tiết không có → 404', async () => {
    const app = await testApp();
    const cats = await app.inject({ url: '/v1/catalog/categories', headers: THO });
    expect(cats.json().items[0]).toMatchObject({ id: 'gach-lat-nen', resourceId: 'tile_floor', groupPrice: { median: 260000 } });
    expect((await app.inject({ url: '/v1/catalog/categories', headers: KHACH })).statusCode).toBe(403);

    const r = await app.inject({ url: '/v1/catalog/materials?category=gach-lat-nen&q=ceramic&page=2&pageSize=10&resourceId=tile_floor', headers: THO });
    expect(r.json()).toMatchObject({ page: 2, pageSize: 10, total: 1, items: [{ id: 'gach-lat-nen:abc', unitPrice: 158000 }], mine: [] });
    // Query gửi estimator: snake_case + offset tính từ trang.
    const sentQs: string[] = [];
    const spy = await testApp({ python: { materials: async (qs) => (sentQs.push(qs), { total: 0, items: [] }) } });
    await spy.inject({ url: '/v1/catalog/materials?q=gạch&resourceId=tile_floor&page=3&pageSize=10&selectable=true', headers: THO });
    expect(Object.fromEntries(new URLSearchParams(sentQs[0]))).toMatchObject({
      q: 'gạch', resource_id: 'tile_floor', offset: '20', limit: '10', selectable: 'true', region: 'da-nang',
    });
    expect((await app.inject({ url: '/v1/catalog/materials?pageSize=500', headers: THO })).statusCode).toBe(400);

    expect((await app.inject({ url: '/v1/catalog/materials/gach-lat-nen:abc', headers: THO })).json().groupPrice.median).toBe(260000);
    expect((await app.inject({ url: '/v1/catalog/materials/khong-co', headers: THO })).statusCode).toBe(404);
  });

  it('vật liệu thợ tự nhập: đơn vị theo nhóm, tìm không dấu cùng bộ lọc, chỉ chủ sửa/xoá, ảnh lên kho ảnh', async () => {
    const app = await testApp();
    const created = await post(app, '/v1/me/materials', THO, {
      categoryId: 'gach-lat-nen', name: 'Gạch Viglacera 60x60 men mờ', brand: 'Viglacera', unitPriceVnd: 210000, note: 'Báo giá đại lý Cầu Giấy 12/2026',
    });
    expect(created.statusCode).toBe(201);
    const m = created.json();
    expect(m).toMatchObject({ unit: 'm2', category: 'Gạch lát nền', resourceId: 'tile_floor', selectable: true, custom: true, source: { label: 'Giá thợ nhập' } });
    expect((await post(app, '/v1/me/materials', THO, { categoryId: 'khong-co', name: 'x', unitPriceVnd: 1 })).statusCode).toBe(400);
    expect((await post(app, '/v1/me/materials', THO, { categoryId: 'gach-lat-nen', name: 'x', unitPriceVnd: 0 })).statusCode).toBe(400);

    const find = (qs: string, h = THO) => app.inject({ url: `/v1/catalog/materials?${qs}`, headers: h }).then((r) => r.json().mine.map((x: { id: string }) => x.id));
    expect(await find('q=gach%20viglacera')).toEqual([m.id]);
    expect(await find('q=men mo&min=200000&max=250000')).toEqual([m.id]);
    expect(await find('max=100000')).toEqual([]);
    expect(await find('resourceId=tile_wall')).toEqual([]);
    expect(await find('q=viglacera', THO2)).toEqual([]);

    const upd = await app.inject({ method: 'PATCH', url: `/v1/me/materials/${m.id}`, headers: THO, payload: { unitPriceVnd: 205000 } });
    expect(upd.json()).toMatchObject({ unitPriceVnd: 205000, unit: 'm2', name: 'Gạch Viglacera 60x60 men mờ' });
    expect((await app.inject({ method: 'PATCH', url: `/v1/me/materials/${m.id}`, headers: THO2, payload: { unitPriceVnd: 1 } })).statusCode).toBe(404);

    const mp = multipart({}, [fakeJpeg('gach')]);
    const photo = await app.inject({ method: 'POST', url: `/v1/me/materials/${m.id}/photo`, headers: { ...THO, ...mp.headers }, payload: mp.payload });
    expect(photo.json().photoUrl).toMatch(/^fake:\/\//);

    expect((await app.inject({ method: 'DELETE', url: `/v1/me/materials/${m.id}`, headers: THO2 })).statusCode).toBe(404);
    expect((await app.inject({ method: 'DELETE', url: `/v1/me/materials/${m.id}`, headers: THO })).statusCode).toBe(204);
    expect((await app.inject({ url: '/v1/me/materials', headers: THO })).json().items).toEqual([]);
  });

  it('dự toán nhận vật liệu đã chọn; giá thợ nhập lấy từ DB; báo giá + PDF ghi sản phẩm, khách xem được', async () => {
    const app = await testApp();
    const { project, roomId } = await confirmedRoom(app);
    const mine = (await post(app, '/v1/me/materials', THO, { categoryId: 'gach-lat-nen', name: 'Gạch Viglacera', unitPriceVnd: 210000, note: 'đại lý' })).json();
    const other = (await post(app, '/v1/me/materials', THO2, { categoryId: 'gach-lat-nen', name: 'Của thợ khác', unitPriceVnd: 1 })).json();
    const url = `/v1/projects/${project.id}/estimates`;

    const stolen = await post(app, url, THO, { items: [{ roomId, surface: 'floor', work: 'tile', materials: { tile_floor: { contractorMaterialId: other.id } } }] });
    expect(stolen.statusCode).toBe(404);
    const both = await post(app, url, THO, { items: [{ roomId, surface: 'floor', work: 'tile', materials: { tile_floor: { materialId: 'a', contractorMaterialId: 'b' } } }] });
    expect(both.statusCode).toBe(400);

    const e = await post(app, url, THO, {
      items: [
        { roomId, surface: 'floor', work: 'tile', materials: { tile_floor: { materialId: 'gach-lat-nen:abc' } } },
        { roomId, surface: 'ceiling', work: 'paint', materials: { paint_interior: { contractorMaterialId: mine.id } } },
      ],
    });
    expect(e.statusCode).toBe(201);
    const sent = e.json().result.echoed.items;
    expect(sent[0].materials).toEqual({ tileFloor: { materialId: 'gach-lat-nen:abc' } });
    // Giá thợ nhập do gateway lấy từ DB gửi estimator (app chỉ gửi id).
    expect(sent[1].materials.paintInterior.custom).toMatchObject({ name: 'Gạch Viglacera', unitPrice: '210000', unit: 'm2', note: 'đại lý' });
    expect(e.json().items[0].materials).toEqual({ tile_floor: { materialId: 'gach-lat-nen:abc' } });

    // Tính thử: cùng body, có kết quả, không lưu dự toán.
    const before = (await app.inject({ url, headers: THO })).json().items.length;
    const pv = await post(app, `${url}/preview`, THO, { items: [{ roomId, surface: 'floor', work: 'tile', materials: { tile_floor: { materialId: 'gach-lat-nen:abc' } } }] });
    expect(pv.statusCode).toBe(200);
    expect(pv.json().lines[0].resources[0].material.name).toBe('SP gach-lat-nen:abc');
    expect((await app.inject({ url, headers: THO })).json().items).toHaveLength(before);
    expect((await post(app, `${url}/preview`, KHACH, { items: [{ roomId, surface: 'floor', work: 'tile' }] })).statusCode).toBe(403);

    const q = await post(app, `/v1/projects/${project.id}/quotes`, THO, { estimateId: e.json().id });
    const lines = q.json().lines;
    expect(lines[0].materials).toEqual([{
      resourceId: 'tile_floor', name: 'SP gach-lat-nen:abc', brand: 'NPG', sizeLabel: '600x600 mm', category: 'Gạch lát nền',
      source: 'Công bố giá MẪU, tr. 1', custom: false, verified: true,
    }]);
    expect(lines[1].materials[0]).toMatchObject({ resourceId: 'paint_interior', custom: true, source: 'Giá thợ nhập: đại lý' });
    expect(JSON.stringify(lines)).not.toContain('unitPrice'); // khách không thấy đơn giá nhập của thợ

    await post(app, `/v1/quotes/${q.json().id}/send`, THO);
    const seen = await app.inject({ url: `/v1/quotes/${q.json().id}`, headers: KHACH });
    expect(seen.json().lines[0].materials[0].name).toBe('SP gach-lat-nen:abc');
    expect((await app.inject({ url: `/v1/quotes/${q.json().id}`, headers: NGUOI_LA })).statusCode).toBe(404);
    const pdf = await app.inject({ url: `/v1/quotes/${q.json().id}/pdf`, headers: KHACH });
    const sentPdf = JSON.parse(pdf.body.replace(/^%PDF-fake quote /, ''));
    expect(sentPdf.quote.lines[0].materials[0]).toMatchObject({ resource_id: 'tile_floor', name: 'SP gach-lat-nen:abc', source: 'Công bố giá MẪU, tr. 1' });
  });
});
