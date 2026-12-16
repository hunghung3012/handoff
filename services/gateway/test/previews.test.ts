import { describe, expect, it } from 'vitest';
import { KHACH, NGUOI_LA, THO, setupProject, testApp, uploadMeasurePhotos, waitPreview } from './helpers.js';

describe('C3: xem trước vật liệu (retexture)', () => {
  it('danh sách mẫu (không giá) + ảnh mẫu public', async () => {
    const app = await testApp();
    const r = await app.inject({ url: '/v1/retexture/textures', headers: THO });
    expect(r.statusCode).toBe(200);
    expect(r.json().items[0]).toEqual({
      id: 'G03', name: 'Gạch vân gỗ sồi 15x80', surfaces: ['floor'], categoryId: 'gach-lat-nen', tileCm: [15, 80], coverCm: 160,
      imageUrl: '/v1/retexture/textures/G03/image',
    });
    expect(JSON.stringify(r.json())).not.toMatch(/price|gia_vnd|Vnd/);
    expect((await app.inject({ url: '/v1/retexture/textures' })).statusCode).toBe(401);

    const img = await app.inject({ url: '/v1/retexture/textures/G03/image' });
    expect(img.statusCode).toBe(200);
    expect(img.headers['content-type']).toBe('image/png');
    expect((await app.inject({ url: '/v1/retexture/textures/XX/image' })).statusCode).toBe(404);
  });

  it('thợ chọn ảnh phòng + mẫu → job nền → ảnh trước/sau lưu như ảnh dự án; khách xem được, người lạ không', async () => {
    const app = await testApp();
    const { project } = await setupProject(app);
    const roomId = project.rooms[0]!.id;
    const [photoId] = await uploadMeasurePhotos(app, project.id, roomId);

    const r = await app.inject({
      method: 'POST', url: `/v1/projects/${project.id}/previews`, headers: THO,
      payload: { photoId, surfaces: { floor: 'G03', wall: 'P02' } },
    });
    expect(r.statusCode).toBe(202);
    expect(r.json()).toMatchObject({ status: 'processing', roomId, sourcePhotoId: photoId, before: null, after: null });

    const v = await waitPreview(app, r.json().id);
    expect(v).toMatchObject({
      status: 'done', mode: 'moge', notes: ['xem trước'],
      applied: [{ surface: 'floor', textureId: 'G03', coveragePct: 30.5 }, { surface: 'wall', textureId: 'P02', coveragePct: 30.5 }],
    });
    expect(v.before.url).toMatch(/^fake:\/\//);
    expect(v.after.thumbUrl).toMatch(/^fake:\/\//);
    expect(v.before.photoId).not.toBe(v.after.photoId);

    // Ảnh trước/sau nằm trong ảnh dự án, loại 'preview', đúng phòng.
    const ph = await app.inject({ url: `/v1/projects/${project.id}/photos?kind=preview`, headers: KHACH });
    expect(ph.json().items).toHaveLength(2);
    expect(ph.json().items[0]).toMatchObject({ kind: 'preview', roomId });
    expect(ph.json().items[0].publicId).toContain(`handoff/projects/${project.id}/preview/`);

    // Khách xem và tự thử phương án khác được; người lạ không.
    expect((await app.inject({ url: `/v1/previews/${v.id}`, headers: KHACH })).statusCode).toBe(200);
    expect((await app.inject({ url: `/v1/previews/${v.id}`, headers: NGUOI_LA })).statusCode).toBe(404);
    const byClient = await app.inject({
      method: 'POST', url: `/v1/projects/${project.id}/previews`, headers: KHACH, payload: { photoId, surfaces: { ceiling: 'T01' } },
    });
    expect(byClient.statusCode).toBe(202);
    await waitPreview(app, byClient.json().id, KHACH);
    const list = await app.inject({ url: `/v1/projects/${project.id}/previews?roomId=${roomId}`, headers: THO });
    expect(list.json().items.map((x: { status: string }) => x.status)).toEqual(['done', 'done']);
    expect(list.json().items[0].surfaces).toEqual({ ceiling: 'T01' }); // mới nhất trước
  });

  it('mẫu sai / sai bề mặt / thiếu bề mặt → 400; ảnh dự án khác → 404; ảnh preview không làm nguồn', async () => {
    const app = await testApp();
    const { project } = await setupProject(app);
    const [photoId] = await uploadMeasurePhotos(app, project.id, project.rooms[0]!.id);
    const post = (payload: object) => app.inject({ method: 'POST', url: `/v1/projects/${project.id}/previews`, headers: THO, payload });

    const unknown = await post({ photoId, surfaces: { floor: 'KHONG' } });
    expect(unknown.statusCode).toBe(400);
    expect(unknown.json().error.message).toContain('Không có mẫu');
    const wrong = await post({ photoId, surfaces: { ceiling: 'P02' } });
    expect(wrong.json().error.message).toContain('không dùng cho trần');
    expect((await post({ photoId, surfaces: {} })).statusCode).toBe(400);
    expect((await post({ photoId: '00000000-0000-4000-8000-000000000000', surfaces: { floor: 'G03' } })).statusCode).toBe(404);

    const ok = await waitPreview(app, (await post({ photoId, surfaces: { floor: 'G03' } })).json().id);
    const again = await post({ photoId: ok.after.photoId, surfaces: { floor: 'G03' } });
    expect(again.statusCode).toBe(400);
  });

  it('vision không dán được → failed kèm lý do', async () => {
    const app = await testApp();
    const { project } = await setupProject(app);
    const [bad] = await uploadMeasurePhotos(app, project.id, project.rooms[0]!.id, ['hong']);
    const r = await app.inject({ method: 'POST', url: `/v1/projects/${project.id}/previews`, headers: THO, payload: { photoId: bad, surfaces: { wall: 'P02' } } });
    const v = await waitPreview(app, r.json().id);
    expect(v).toMatchObject({ status: 'failed', before: null, after: null });
    expect(v.error).toContain('bề mặt');
  });
});
