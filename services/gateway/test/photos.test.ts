import { describe, expect, it } from 'vitest';
import { KHACH, NGUOI_LA, THO, fakeJpeg, multipart, setupProject, testApp } from './helpers.js';

describe('ảnh dự án (ADR-0007, FakeStorage trong test)', () => {
  it('thợ tải ảnh đo theo phòng; trùng nội dung → trả ảnh cũ; khách đã chấp nhận xem được, người lạ không', async () => {
    const app = await testApp();
    const { project } = await setupProject(app);
    const roomId = project.rooms[0]!.id;
    const m = multipart({ kind: 'measure', roomId }, [fakeJpeg('1'), fakeJpeg('2')]);
    const up = await app.inject({ method: 'POST', url: `/v1/projects/${project.id}/photos`, headers: { ...THO, ...m.headers }, payload: m.payload });
    expect(up.statusCode).toBe(201);
    const items = up.json().items;
    expect(items).toHaveLength(2);
    expect(items[0]).toMatchObject({ kind: 'measure', roomId, format: 'jpg', duplicate: false });
    expect(items[0].publicId).toContain(`handoff/projects/${project.id}/measure/`);
    expect(items[0].thumbUrl).toMatch(/^fake:\/\//);

    const again = multipart({ kind: 'measure', roomId }, [fakeJpeg('1')]);
    const dup = await app.inject({ method: 'POST', url: `/v1/projects/${project.id}/photos`, headers: { ...THO, ...again.headers }, payload: again.payload });
    expect(dup.json().items[0]).toMatchObject({ id: items[0].id, duplicate: true });

    const list = await app.inject({ url: `/v1/projects/${project.id}/photos?roomId=${roomId}`, headers: KHACH });
    expect(list.json().items).toHaveLength(2);
    const url = await app.inject({ url: `/v1/photos/${items[0].id}/url`, headers: KHACH });
    expect(url.json().url).toMatch(/^fake:\/\//);
    expect(new Date(url.json().expiresAt).getTime()).toBeGreaterThan(Date.now());
    expect((await app.inject({ url: `/v1/photos/${items[0].id}/url`, headers: NGUOI_LA })).statusCode).toBe(404);
  });

  it('khách không tải ảnh đo; tải ảnh bàn giao được; thiếu ảnh / sai loại → 400', async () => {
    const app = await testApp();
    const { project } = await setupProject(app);
    const m = multipart({ kind: 'measure' }, [fakeJpeg('x')]);
    expect((await app.inject({ method: 'POST', url: `/v1/projects/${project.id}/photos`, headers: { ...KHACH, ...m.headers }, payload: m.payload })).statusCode).toBe(403);
    const h = multipart({ kind: 'handover' }, [fakeJpeg('y')]);
    expect((await app.inject({ method: 'POST', url: `/v1/projects/${project.id}/photos`, headers: { ...KHACH, ...h.headers }, payload: h.payload })).statusCode).toBe(201);
    const none = multipart({ kind: 'measure' }, []);
    expect((await app.inject({ method: 'POST', url: `/v1/projects/${project.id}/photos`, headers: { ...THO, ...none.headers }, payload: none.payload })).statusCode).toBe(400);
    const badKind = multipart({ kind: 'selfie' }, [fakeJpeg('z')]);
    expect((await app.inject({ method: 'POST', url: `/v1/projects/${project.id}/photos`, headers: { ...THO, ...badKind.headers }, payload: badKind.payload })).statusCode).toBe(400);
    const notImage = multipart({ kind: 'survey' }, [Buffer.from('hello')]);
    expect((await app.inject({ method: 'POST', url: `/v1/projects/${project.id}/photos`, headers: { ...THO, ...notImage.headers }, payload: notImage.payload })).statusCode).toBe(400);
  });

  it('đo bằng ảnh của dự án khác → 404', async () => {
    const app = await testApp();
    const { project } = await setupProject(app);
    const r = await app.inject({
      method: 'POST', url: `/v1/projects/${project.id}/rooms/${project.rooms[0]!.id}/measurements/photo`, headers: THO,
      payload: { photoIds: ['00000000-0000-4000-8000-000000000000', '00000000-0000-4000-8000-000000000001'], scale: { markerMm: 150 } },
    });
    expect(r.statusCode).toBe(404);
  });
});
