import { describe, expect, it } from 'vitest';
import { fakePython, KHACH, THO, post, setupEstimate, testApp, testStore } from './helpers.js';

type App = Awaited<ReturnType<typeof testApp>>;

/** multipart tay như material-imports.test.ts: fakePython đọc nội dung file như JSON kết quả parse. */
function upload(app: App, content: object) {
  const b = '----handofftest';
  const body = Buffer.concat([
    Buffer.from(`--${b}\r\nContent-Disposition: form-data; name="mode"\r\n\r\ntemplate\r\n`),
    Buffer.from(`--${b}\r\nContent-Disposition: form-data; name="file"; filename="bg.xlsx"\r\nContent-Type: application/octet-stream\r\n\r\n`),
    Buffer.from(JSON.stringify(content)),
    Buffer.from(`\r\n--${b}--\r\n`),
  ]);
  return app.inject({ method: 'POST', url: '/v1/me/materials/imports', headers: { ...THO, 'content-type': `multipart/form-data; boundary=${b}` }, payload: body });
}

async function commit(app: App, content: object) {
  const id = (await upload(app, content)).json().id;
  return (await app.inject({ method: 'POST', url: `/v1/me/materials/imports/${id}/commit`, headers: THO, payload: {} })).json();
}

const ROW = { row: 2, name: 'Gạch vân gỗ 60x60', category_id: 'gach-lat-nen', unit: 'm2', unit_price_vnd: 185000, brand: 'Viglacera' };

/** Lịch sử giá qua API chi tiết (bước [2]). */
async function history(app: App, id: string) {
  const r = await app.inject({ url: `/v1/me/materials/${id}`, headers: THO });
  return r.json().priceHistory as { unitPriceVnd: number; via: string; priceSource: string }[];
}

describe('C6 [1]: lịch sử giá vật liệu', () => {
  it('tạo tay → 1 mốc; sửa không đổi giá → vẫn 1; đổi giá → 2 (mới trước)', async () => {
    const app = await testApp();
    const m = (await app.inject({ method: 'POST', url: '/v1/me/materials', headers: THO, payload: { categoryId: 'gach-lat-nen', name: 'Gạch A', unitPriceVnd: 100000 } })).json();
    expect(await history(app, m.id)).toMatchObject([{ unitPriceVnd: 100000, via: 'manual', priceSource: 'manual' }]);
    await app.inject({ method: 'PATCH', url: `/v1/me/materials/${m.id}`, headers: THO, payload: { name: 'Gạch A1' } });
    expect(await history(app, m.id)).toHaveLength(1);
    await app.inject({ method: 'PATCH', url: `/v1/me/materials/${m.id}`, headers: THO, payload: { unitPriceVnd: 110000 } });
    expect((await history(app, m.id)).map((x) => x.unitPriceVnd)).toEqual([110000, 100000]);
  });

  it('nhập file: tạo + cập nhật khi giá đổi (via template); nhập lại cùng giá không thêm mốc; xoá vật liệu mất lịch sử', async () => {
    const store = await testStore();
    const app = await testApp({ store });
    expect(await commit(app, { rows: [ROW] })).toMatchObject({ created: 1 });
    const id = (await app.inject({ url: '/v1/me/materials', headers: THO })).json().items[0].id;
    expect(await commit(app, { rows: [{ ...ROW, unit_price_vnd: 194000 }], v: 2 })).toMatchObject({ updated: 1 });
    expect(await commit(app, { rows: [{ ...ROW, unit_price_vnd: 194000 }], v: 3 })).toMatchObject({ updated: 1 });
    const h = await history(app, id);
    expect(h.map((x) => [x.unitPriceVnd, x.via, x.priceSource])).toEqual([[194000, 'template', 'document'], [185000, 'template', 'document']]);

    expect((await app.inject({ method: 'DELETE', url: `/v1/me/materials/${id}`, headers: THO })).statusCode).toBe(204);
    expect((await app.inject({ url: `/v1/me/materials/${id}`, headers: THO })).statusCode).toBe(404);
    expect(await store.materialPriceHistory.listByMaterial(id)).toEqual([]); // ON DELETE CASCADE
  });
});

describe('C6 [2]: chi tiết vật liệu + thêm từ Sở XD', () => {
  it('chi tiết: dự toán đang dùng; vật liệu người khác → 404', async () => {
    const app = await testApp();
    const { project, roomId } = await setupEstimate(app);
    const mine = (await post(app, '/v1/me/materials', THO, { categoryId: 'gach-lat-nen', name: 'Gạch của tôi', unitPriceVnd: 150000 })).json();
    let d = (await app.inject({ url: `/v1/me/materials/${mine.id}`, headers: THO })).json();
    expect(d).toMatchObject({ material: { id: mine.id, name: 'Gạch của tôi' }, usedIn: [] });

    const e = await post(app, `/v1/projects/${project.id}/estimates`, THO, {
      items: [{ roomId, surface: 'floor', work: 'tile', materials: { tile_floor: { contractorMaterialId: mine.id } } }],
    });
    expect(e.statusCode).toBe(201);
    d = (await app.inject({ url: `/v1/me/materials/${mine.id}`, headers: THO })).json();
    expect(d.usedIn).toEqual([expect.objectContaining({ projectId: project.id, projectName: 'Nhà anh An', estimateId: e.json().id })]);

    expect((await app.inject({ url: `/v1/me/materials/${mine.id}`, headers: { 'x-dev-user': 'tho2:contractor' } })).statusCode).toBe(404);
    expect((await app.inject({ url: `/v1/me/materials/${mine.id}`, headers: KHACH })).statusCode).toBe(403);
  });

  it('C1 [3.1] nhóm giữ đơn vị công bố: nhận đơn vị thợ chọn, giữ khi sửa giá; nhóm quy đổi bỏ qua đơn vị app gửi', async () => {
    const base = fakePython;
    const cats = async (region: string) => {
      const c = (await base.materialCategories(region)) as { items: object[] };
      return { ...c, items: [...c.items, { id: 'day-dien', name: 'Dây điện', unit: 'm', resource_id: null, keep_unit: true, brands: [], sizes: [] }] };
    };
    const app = await testApp({ python: { ...base, materialCategories: cats } });
    const w = await post(app, '/v1/me/materials', THO, { categoryId: 'day-dien', name: 'CV 2.5', unitPriceVnd: 1300000, unit: 'cuộn' });
    expect(w.json()).toMatchObject({ unit: 'cuộn', selectable: false });
    const u = await app.inject({ method: 'PATCH', url: `/v1/me/materials/${w.json().id}`, headers: THO, payload: { unitPriceVnd: 1350000 } });
    expect(u.json()).toMatchObject({ unit: 'cuộn', unitPriceVnd: 1350000 });
    const t = await post(app, '/v1/me/materials', THO, { categoryId: 'gach-lat-nen', name: 'Gạch', unitPriceVnd: 200000, unit: 'viên' });
    expect(t.json().unit).toBe('m2');
    expect((await post(app, '/v1/me/materials', THO, { categoryId: 'day-dien', name: 'x', unitPriceVnd: 1, unit: 'bậy' })).statusCode).toBe(400);
  });

  it('fromCatalogId: giá công bố lấy ở server (bỏ giá app gửi), nguồn Sở XD; khác nhóm → 400; không có → 404', async () => {
    const app = await testApp();
    const r = await post(app, '/v1/me/materials', THO, {
      categoryId: 'gach-lat-nen', name: 'Gạch granite 80*80 cm', unitPriceVnd: 1, fromCatalogId: 'gach-lat-nen:xyz',
    });
    expect(r.statusCode).toBe(201);
    expect(r.json()).toMatchObject({ unitPriceVnd: 285000, priceSource: 'catalog', priceRef: 'gach-lat-nen:xyz', source: { label: 'Giá tham khảo Sở XD' } });
    expect(await history(app, r.json().id)).toMatchObject([{ unitPriceVnd: 285000, via: 'catalog', priceSource: 'catalog' }]);

    const wrong = await post(app, '/v1/me/materials', THO, { categoryId: 'keo-dan-gach', name: 'x', unitPriceVnd: 1, fromCatalogId: 'gach-lat-nen:xyz' });
    expect(wrong.statusCode).toBe(400);
    const none = await post(app, '/v1/me/materials', THO, { categoryId: 'gach-lat-nen', name: 'x', unitPriceVnd: 1, fromCatalogId: 'khong-co' });
    expect(none.statusCode).toBe(404);
  });
});
