import { describe, expect, it } from 'vitest';
import { KHACH, THO, setupEstimate, setupProject, testApp } from './helpers.js';

async function confirmedRoom(app: Awaited<ReturnType<typeof testApp>>) {
  const { project } = await setupProject(app);
  const roomId = project.rooms[0]!.id;
  const m = await app.inject({
    method: 'POST', url: `/v1/projects/${project.id}/rooms/${roomId}/measurements`, headers: THO,
    payload: { lengthM: '4', widthM: '3', heightM: '2.5', openings: [{ widthM: '1', heightM: '2' }] },
  });
  await app.inject({ method: 'POST', url: `/v1/measurements/${m.json().id}/confirm`, headers: THO, payload: {} });
  return { project, roomId };
}

describe('C2 + D2: chọn hạng mục → dự toán', () => {
  it('D2 [2.3]: nhập tay ở phòng chưa đo, việc chung và sàn làm một phần', async () => {
    const app = await testApp();
    const { project } = await setupProject(app);
    const url = `/v1/projects/${project.id}/estimates`;
    const create = (...items: object[]) => app.inject({ method: 'POST', url, headers: THO, payload: { items } });
    const manual = { surface: 'other', work: 'BA.18202' };
    const floor = { surface: 'floor', work: 'tile', roomId: project.rooms[0]!.id };
    for (const quantity of [undefined, 0, -1, '0.000', '1.0001', '1000000.001', 1000001, '1e2', '']) {
      expect((await create({ ...manual, quantity })).statusCode).toBe(400);
    }
    expect((await create({ surface: 'wall', work: 'paint' })).statusCode).toBe(400);
    expect((await create({ ...floor, roomId: 'missing', quantity: 2 })).statusCode).toBe(404);
    const result = await create({ ...floor, quantity: '1.230' }, { ...manual, quantity: 0.001 },
      { surface: 'wall', work: 'paint', quantity: '1000000.000' });
    expect(result.statusCode).toBe(201);
    expect(result.json().items).toMatchObject([
      { quantity: '1.230', quantitySource: 'manual' },
      { quantity: '0.001', quantitySource: 'manual', roomName: 'Việc chung' },
      { quantity: '1000000.000', quantitySource: 'manual' },
    ]);
    expect(result.json().result.echoed.items[1].room).toBe('Việc chung');
    const common = { ...manual, quantity: 1 };
    expect((await create(common, common)).statusCode).toBe(400);
    expect((await create({ ...floor, quantity: 1 }, { ...floor, work: 'AK.51240', quantity: 2 })).statusCode).toBe(400);
    expect((await app.inject({ url, headers: THO })).json().items).toHaveLength(1);
  });

  it('C4 [2.3]: khóa cũ và mã cùng định mức, so sánh cả việc chung', async () => {
    const app = await testApp();
    const { project, roomId, estimate } = await setupEstimate(app);
    const url = `/v1/projects/${project.id}/estimates`;
    const b = (await app.inject({ method: 'POST', url, headers: THO, payload: { items: [
      { roomId, surface: 'floor', work: 'AK.51240', quantity: '3.15' },
      { surface: 'other', work: 'BA.18202', quantity: '1' },
    ] } })).json();
    expect(b.result.echoed.items[0]).not.toHaveProperty('roomDims');
    const c = await app.inject({ method: 'POST', url: url + '/compare', headers: THO,
      payload: { estimateIds: [estimate.id, b.id] } });
    expect(c.json().rows.map((r: { key: string }) => r.key)).toEqual(['Phòng ngủ|floor|tile', 'Việc chung|other|BA.18202']);
  });
  it('khối lượng lấy từ số đo đã xác nhận (tường đã trừ cửa), kết quả camelCase được lưu', async () => {
    const app = await testApp();
    const { project, roomId } = await confirmedRoom(app);
    const r = await app.inject({
      method: 'POST', url: `/v1/projects/${project.id}/estimates`, headers: THO,
      payload: {
        items: [
          { roomId, surface: 'floor', work: 'tile', priceOverrides: { tile: { min: 300000, median: 350000, max: 400000, reason: 'Khách chọn gạch 60x60' } } },
          { roomId, surface: 'wall', work: 'paint' },
          { roomId, surface: 'ceiling', work: 'paint' },
        ],
      },
    });
    expect(r.statusCode).toBe(201);
    const e = r.json();
    expect(e.items[0].quantitySource).toBe('measured');
    // sàn 4×3 = 12; tường (2×7×2.5) − 2 = 33; trần 12
    expect(e.items.map((i: { quantity: string }) => i.quantity)).toEqual(['12.00', '33.00', '12.00']);
    // Body đã gửi estimator (fake trả lại nguyên văn; khi lưu bị đổi khoá sang camelCase).
    const sent = e.result.echoed;
    expect(sent.items[0].priceOverrides.tile.reason).toBe('Khách chọn gạch 60x60');
    expect(sent.markup).toEqual({ overheadPct: 10, profitPct: 8, vatPct: 10 });
    expect(e.result.lines[0].directCost.median).toBe(1200000);
    expect(e.result.totals.total.median).toBe(4848133);
    expect(e.result.stalePrices).toBe(true);

    const list = await app.inject({ url: `/v1/projects/${project.id}/estimates`, headers: THO });
    expect(list.json().items).toHaveLength(1);
    // Dự toán là nội bộ của thợ.
    expect((await app.inject({ url: `/v1/estimates/${e.id}`, headers: KHACH })).statusCode).toBe(403);
  });

  it('phòng chưa xác nhận số đo → 409; ghi đè giá thiếu lý do → 400; trùng hạng mục → 400', async () => {
    const app = await testApp();
    const { project } = await setupProject(app);
    const roomId = project.rooms[0]!.id;
    const url = `/v1/projects/${project.id}/estimates`;
    const noMeasure = await app.inject({ method: 'POST', url, headers: THO, payload: { items: [{ roomId, surface: 'floor', work: 'tile' }] } });
    expect(noMeasure.statusCode).toBe(409);
    const noReason = await app.inject({
      method: 'POST', url, headers: THO,
      payload: { items: [{ roomId, surface: 'floor', work: 'tile', priceOverrides: { tile: { min: 1, median: 2, max: 3, reason: '' } } }] },
    });
    expect(noReason.statusCode).toBe(400);
    const app2 = await testApp();
    const r2 = await confirmedRoom(app2);
    const dup = await app2.inject({
      method: 'POST', url: `/v1/projects/${r2.project.id}/estimates`, headers: THO,
      payload: { items: [{ roomId: r2.roomId, surface: 'floor', work: 'tile' }, { roomId: r2.roomId, surface: 'floor', work: 'tile' }] },
    });
    expect(dup.statusCode).toBe(400);
  });

  it('catalog công việc theo khu vực dự án', async () => {
    const app = await testApp();
    const { project } = await setupProject(app);
    const r = await app.inject({ url: `/v1/projects/${project.id}/catalog/works`, headers: THO });
    expect(r.json().items[0]).toMatchObject({ surface: 'floor', work: 'tile', normCode: 'AK.51240' });
  });
});

describe('C4: so sánh phương án', () => {
  it('2 dự toán có tên → so theo dòng + tổng ở mức giá chọn; đổi tên; sai dự án / trùng → lỗi; khách không dùng', async () => {
    const app = await testApp();
    const { project, roomId, estimate } = await setupEstimate(app);
    const b = await app.inject({
      method: 'POST', url: `/v1/projects/${project.id}/estimates`, headers: THO,
      payload: { name: 'Cao cấp', items: [{ roomId, surface: 'floor', work: 'tile', materials: { tile_floor: { materialId: 'gach-lat-nen:abc' } } }, { roomId, surface: 'ceiling', work: 'paint' }] },
    });
    expect(b.json().name).toBe('Cao cấp');
    const ren = await app.inject({ method: 'PATCH', url: `/v1/estimates/${estimate.id}`, headers: THO, payload: { name: 'Cơ bản' } });
    expect(ren.json().name).toBe('Cơ bản');

    const url = `/v1/projects/${project.id}/estimates/compare`;
    const c = await app.inject({ method: 'POST', url, headers: THO, payload: { estimateIds: [estimate.id, b.json().id], tier: 'max' } });
    expect(c.statusCode).toBe(200);
    const d = c.json();
    expect(d.tier).toBe('max');
    expect(d.options.map((o: { name: string }) => o.name)).toEqual(['Cơ bản', 'Cao cấp']);
    expect(d.rows.map((r: { key: string }) => r.key)).toEqual(['Phòng ngủ|floor|tile', 'Phòng ngủ|ceiling|paint']);
    expect(d.rows[0].details).toEqual([null, 'SP gach-lat-nen:abc']);
    expect(d.rows[1].diffsVnd).toEqual([null, null]); // phương án gốc không có sơn trần
    expect(d.totalsVnd).toEqual([7000000, 7000000]);

    expect((await app.inject({ method: 'POST', url, headers: THO, payload: { estimateIds: [estimate.id, estimate.id] } })).statusCode).toBe(400);
    expect((await app.inject({ method: 'POST', url, headers: THO, payload: { estimateIds: [estimate.id] } })).statusCode).toBe(400);
    expect((await app.inject({ method: 'POST', url, headers: THO, payload: { estimateIds: [estimate.id, '00000000-0000-4000-8000-000000000000'] } })).statusCode).toBe(404);
    expect((await app.inject({ method: 'POST', url, headers: KHACH, payload: { estimateIds: [estimate.id, b.json().id] } })).statusCode).toBe(403);
  });
});

describe('D3: gạch theo sơ đồ cắt', () => {
  it('gửi kích thước sàn đã xác nhận cho hạng mục sàn (không cho tường / trần)', async () => {
    const seen: unknown[] = [];
    const app = await testApp({
      python: {
        quoteCalc: async (body) => {
          seen.push(body);
          const { fakePython } = await import('./helpers.js');
          return fakePython.quoteCalc(body);
        },
      },
    });
    const { project } = await setupProject(app);
    const roomId = project.rooms[0]!.id;
    const m = await app.inject({
      method: 'POST', url: `/v1/projects/${project.id}/rooms/${roomId}/measurements`, headers: THO,
      payload: { lengthM: '4', widthM: '3', heightM: '2.5' },
    });
    await app.inject({ method: 'POST', url: `/v1/measurements/${m.json().id}/confirm`, headers: THO, payload: {} });
    const e = await app.inject({
      method: 'POST', url: `/v1/projects/${project.id}/estimates`, headers: THO,
      payload: { items: [{ roomId, surface: 'floor', work: 'tile' }, { roomId, surface: 'wall', work: 'paint' }] },
    });
    expect(e.statusCode).toBe(201);
    const items = (seen.at(-1) as { items: { surface: string; room_dims?: object }[] }).items;
    expect(items[0]!.room_dims).toEqual({ length_m: '4', width_m: '3' });
    expect(items[1]!.room_dims).toBeUndefined();
    expect(e.json().items[0].dims).toBeUndefined(); // không lưu trường phụ vào dự toán
  });
});
