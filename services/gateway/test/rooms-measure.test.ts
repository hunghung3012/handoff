import { describe, expect, it } from 'vitest';
import { KHACH, NGUOI_LA, THO, setupProject, testApp, uploadMeasurePhotos, waitMeasurement } from './helpers.js';

describe('B1–B5: phòng + số đo', () => {
  it('nhập tay → xác nhận (có trừ cửa) → diện tích từ estimator', async () => {
    const app = await testApp();
    const { project } = await setupProject(app);
    const roomId = project.rooms[0]!.id;

    const m = await app.inject({
      method: 'POST', url: `/v1/projects/${project.id}/rooms/${roomId}/measurements`, headers: THO,
      payload: { lengthM: '2,73', widthM: 2.42, heightM: '2.27' },
    });
    expect(m.statusCode).toBe(201);
    expect(m.json()).toMatchObject({ status: 'awaiting_confirmation', source: 'manual', lengthM: '2.73', widthM: '2.42' });

    // Khách không xác nhận được.
    const byClient = await app.inject({ method: 'POST', url: `/v1/measurements/${m.json().id}/confirm`, headers: KHACH, payload: {} });
    expect(byClient.statusCode).toBe(403);

    const c = await app.inject({
      method: 'POST', url: `/v1/measurements/${m.json().id}/confirm`, headers: THO,
      payload: { openings: [{ name: 'cửa đi', widthM: '0.8', heightM: '2.1' }] },
    });
    expect(c.statusCode).toBe(200);
    expect(c.json().status).toBe('confirmed');
    expect(c.json().areas).toEqual({
      floorM2: '6.61', ceilingM2: '6.61', perimeterM: '10.30', wallGrossM2: '23.38', openingsM2: '1.68', wallNetM2: '21.70',
    });

    const again = await app.inject({ method: 'POST', url: `/v1/measurements/${m.json().id}/confirm`, headers: THO, payload: {} });
    expect(again.json().error.code).toBe('INVALID_TRANSITION');

    // Khách đã chấp nhận xem được phòng + số đo; người lạ không.
    const rooms = await app.inject({ url: `/v1/projects/${project.id}/rooms`, headers: KHACH });
    expect(rooms.json().items[0].measurement.areas.floorM2).toBe('6.61');
    expect((await app.inject({ url: `/v1/projects/${project.id}/rooms`, headers: NGUOI_LA })).statusCode).toBe(404);
  });

  it('ảnh → job nền → chờ xác nhận, thợ sửa số AI trước khi xác nhận; AI gốc được giữ', async () => {
    const app = await testApp();
    const { project } = await setupProject(app);
    const roomId = project.rooms[0]!.id;
    const photoIds = await uploadMeasurePhotos(app, project.id, roomId);
    const r = await app.inject({
      method: 'POST', url: `/v1/projects/${project.id}/rooms/${roomId}/measurements/photo`, headers: THO,
      payload: { photoIds, scale: { knownLengthM: 2.73 } },
    });
    expect(r.statusCode).toBe(202);
    expect(r.json().status).toBe('processing');

    const m = await waitMeasurement(app, r.json().id);
    expect(m).toMatchObject({ status: 'awaiting_confirmation', lengthM: '2.73', widthM: '2.436', heightM: '2.296' });

    const c = await app.inject({
      method: 'POST', url: `/v1/measurements/${m.id}/confirm`, headers: THO, payload: { widthM: '2.42', heightM: '2.27' },
    });
    expect(c.json()).toMatchObject({ status: 'confirmed', widthM: '2.42', heightM: '2.27' });
    expect(c.json().aiResult).toMatchObject({ widthM: '2.436', mode: 'moge' });
    expect(c.json().photoIds).toEqual(photoIds);
  });

  it('ảnh hỏng → failed kèm lý do; thiếu thang đo → 400', async () => {
    const app = await testApp();
    const { project } = await setupProject(app);
    const url = `/v1/projects/${project.id}/rooms/${project.rooms[0]!.id}/measurements/photo`;
    const roomId = project.rooms[0]!.id;
    const bad = await uploadMeasurePhotos(app, project.id, roomId, ['hong', 'b2']);
    const r = await app.inject({ method: 'POST', url, headers: THO, payload: { photoIds: bad, scale: { markerMm: 150 } } });
    const m = await waitMeasurement(app, r.json().id);
    expect(m.status).toBe('failed');
    expect(m.error).toContain('mặt sàn');

    const noScale = await app.inject({ method: 'POST', url, headers: THO, payload: { photoIds: bad, scale: {} } });
    expect(noScale.statusCode).toBe(400);
  });

  it('thêm + đổi tên phòng; số đo không hợp lệ → 400', async () => {
    const app = await testApp();
    const { project } = await setupProject(app);
    const add = await app.inject({ method: 'POST', url: `/v1/projects/${project.id}/rooms`, headers: THO, payload: { name: 'Bếp', kind: 'kitchen' } });
    expect(add.statusCode).toBe(201);
    expect(add.json().kind).toBe('kitchen');
    const ren = await app.inject({ method: 'PATCH', url: `/v1/projects/${project.id}/rooms/${add.json().id}`, headers: THO, payload: { name: 'Bếp + ăn' } });
    expect(ren.json()).toMatchObject({ name: 'Bếp + ăn', kind: 'kitchen' });
    const kind = await app.inject({ method: 'PATCH', url: `/v1/projects/${project.id}/rooms/${add.json().id}`, headers: THO, payload: { kind: 'balcony' } });
    expect(kind.json()).toMatchObject({ name: 'Bếp + ăn', kind: 'balcony' });
    expect((await app.inject({ method: 'PATCH', url: `/v1/projects/${project.id}/rooms/${add.json().id}`, headers: THO, payload: { kind: 'garage' } })).statusCode).toBe(400);
    // Khu vực tạo cùng dự án không ghi loại → 'other'.
    expect(project.rooms[0]).toMatchObject({ kind: 'other' });
    const bad = await app.inject({
      method: 'POST', url: `/v1/projects/${project.id}/rooms/${add.json().id}/measurements`, headers: THO,
      payload: { lengthM: '-2', widthM: '2', heightM: '2' },
    });
    expect(bad.statusCode).toBe(400);
    expect((await app.inject({ url: `/v1/projects/${project.id}/rooms`, headers: THO })).json().items).toHaveLength(2);
  });
});
