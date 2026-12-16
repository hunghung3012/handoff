import { describe, expect, it } from 'vitest';
import { KHACH, NGUOI_LA, THO, fakeJpeg, multipart, post, setupContract, testApp } from './helpers.js';

type App = Awaited<ReturnType<typeof testApp>>;

async function upload(app: App, projectId: string, kind: string, headers: Record<string, string>, tags: string[]) {
  const m = multipart({ kind }, tags.map(fakeJpeg));
  const r = await app.inject({ method: 'POST', url: `/v1/projects/${projectId}/photos`, headers: { ...headers, ...m.headers }, payload: m.payload });
  expect(r.statusCode).toBe(201);
  return (r.json().items as { id: string }[]).map((x) => x.id);
}

describe('F1 + H1: ảnh tiến độ và punch list lên Cloudinary như ảnh dự án (ADR-0007)', () => {
  it('F1: thợ gửi id ảnh tiến độ; nhật ký trả ảnh thu nhỏ + gốc ký; khách xem được', async () => {
    const app = await testApp();
    const { project } = await setupContract(app);
    const ids = await upload(app, project.id, 'progress', THO, ['tien-do-1', 'tien-do-2']);
    const url = `/v1/projects/${project.id}/progress`;

    const r = await app.inject({ method: 'PUT', url, headers: THO, payload: { lines: [{ index: 0, percent: 40 }], note: 'Lát 40%', photoIds: ids } });
    expect(r.statusCode).toBe(200);
    const h = (await app.inject({ url, headers: KHACH })).json().history[0];
    expect(h.photoIds).toEqual(ids);
    expect(h.photos).toHaveLength(2);
    expect(h.photos[0]).toMatchObject({ id: ids[0] });
    expect(h.photos[0].thumbUrl).toMatch(/^fake:\/\//);
    expect(h.photos[0].url).toMatch(/^fake:\/\//);
  });

  it('F1: ảnh sai loại / dự án khác → lỗi, không ghi nhật ký; gửi chuỗi ảnh kiểu cũ → 400 có hướng dẫn', async () => {
    const app = await testApp();
    const { project } = await setupContract(app);
    const cl = await post(app, '/v1/clients', THO, { name: 'Chị Bình', phone: '0912345678' });
    const other = (await post(app, '/v1/projects', THO, { clientId: cl.json().id, name: 'Nhà khác', address: 'Hà Đông', rooms: [] })).json().project;
    const url = `/v1/projects/${project.id}/progress`;
    const lines = [{ index: 0, percent: 10 }];

    const survey = await upload(app, project.id, 'survey', THO, ['ks']);
    const wrongKind = await app.inject({ method: 'PUT', url, headers: THO, payload: { lines, photoIds: survey } });
    expect(wrongKind.statusCode).toBe(400);
    expect(wrongKind.json().error.message).toContain("cần progress");

    const foreign = await upload(app, other.id, 'progress', THO, ['khac']);
    expect((await app.inject({ method: 'PUT', url, headers: THO, payload: { lines, photoIds: foreign } })).statusCode).toBe(404);

    const legacy = await app.inject({ method: 'PUT', url, headers: THO, payload: { lines, photos: ['data:image/jpeg;base64,AAAA'] } });
    expect(legacy.statusCode).toBe(400);
    expect(JSON.stringify(legacy.json())).toContain('photoIds');

    expect((await app.inject({ url, headers: THO })).json().history).toHaveLength(0);
  });

  it('H1: khách chụp lỗi, thợ chụp đã sửa → danh sách có ảnh; ảnh dự án khác / chuỗi cũ bị từ chối', async () => {
    const app = await testApp();
    const c = await setupContract(app);
    const pid = c.project.id;
    await app.inject({ method: 'PUT', url: `/v1/projects/${pid}/progress`, headers: THO, payload: { lines: [{ index: 0, percent: 30 }] } });

    const [loi] = await upload(app, pid, 'handover', KHACH, ['loi-gach']);
    const a = await post(app, `/v1/projects/${pid}/punch-items`, KHACH, { note: 'Gạch mẻ', photoId: loi });
    expect(a.statusCode).toBe(201);
    expect(a.json()).toMatchObject({ photoId: loi, photo: { id: loi }, fixPhoto: null });

    const [sua] = await upload(app, pid, 'progress', THO, ['da-sua']);
    const f = await post(app, `/v1/punch-items/${a.json().id}/fix`, THO, { note: 'Đã thay', photoId: sua });
    expect(f.json()).toMatchObject({ status: 'fixed', fixPhotoId: sua, fixPhoto: { id: sua } });

    const list = (await app.inject({ url: `/v1/projects/${pid}/punch-items`, headers: KHACH })).json().items;
    expect(list[0].photo.thumbUrl).toMatch(/^fake:\/\//);
    expect(list[0].fixPhoto.url).toMatch(/^fake:\/\//);
    expect((await app.inject({ url: `/v1/projects/${pid}/punch-items`, headers: NGUOI_LA })).statusCode).toBe(404);

    // Khách không gắn được ảnh tiến độ (chỉ ảnh bàn giao); chuỗi ảnh kiểu cũ → 400.
    expect((await post(app, `/v1/projects/${pid}/punch-items`, KHACH, { note: 'x', photoId: sua })).statusCode).toBe(400);
    const legacy = await post(app, `/v1/projects/${pid}/punch-items`, KHACH, { note: 'x', photo: 'data:image/jpeg;base64,AA' });
    expect(legacy.statusCode).toBe(400);
    expect(JSON.stringify(legacy.json())).toContain('photoId');
  });
});

describe('G2 + F3: ảnh chuyển khoản và ảnh phát sinh lên Cloudinary', () => {
  it('G2: khách tải ảnh chuyển khoản (kind payment) → báo đã trả kèm id → thợ thấy ảnh; chuỗi cũ → 400', async () => {
    const app = await testApp();
    const { project } = await setupContract(app);
    const ms = (await app.inject({ url: `/v1/projects/${project.id}/milestones`, headers: KHACH })).json().items;
    const legacy = await post(app, `/v1/milestones/${ms[0].id}/pay`, KHACH, { proofPhotos: ['data:image/jpeg;base64,AA'] });
    expect(legacy.statusCode).toBe(400);
    expect(JSON.stringify(legacy.json())).toContain('proofPhotoIds');
    const [ck] = await upload(app, project.id, 'payment', KHACH, ['chuyen-khoan']);
    const paid = await post(app, `/v1/milestones/${ms[0].id}/pay`, KHACH, { note: 'CK VCB', proofPhotoIds: [ck] });
    expect(paid.json()).toMatchObject({ status: 'client_paid', proofPhotoIds: [ck], proofPhotos: [{ id: ck }] });
    const seen = (await app.inject({ url: `/v1/projects/${project.id}/milestones`, headers: THO })).json().items[0];
    expect(seen.proofPhotos[0].thumbUrl).toMatch(/^fake:\/\//);
  });

  it('F3: thợ gắn ảnh hiện trạng (survey/progress) vào phát sinh; ảnh chuyển khoản / chuỗi cũ bị từ chối', async () => {
    const app = await testApp();
    const { project, roomId } = await setupContract(app);
    const [ht] = await upload(app, project.id, 'survey', THO, ['hien-trang']);
    const lines = [{ changeType: 'add', roomId, surface: 'wall', work: 'paint', quantity: '5' }];
    const co = await post(app, `/v1/projects/${project.id}/change-orders`, THO, { reason: 'Tường nứt', lines, photoIds: [ht] });
    expect(co.statusCode).toBe(201);
    expect(co.json().photoIds).toEqual([ht]);
    const list = (await app.inject({ url: `/v1/projects/${project.id}/change-orders`, headers: THO })).json().items;
    expect(list[0].photos[0]).toMatchObject({ id: ht });

    const [ck] = await upload(app, project.id, 'payment', KHACH, ['ck2']);
    expect((await post(app, `/v1/projects/${project.id}/change-orders`, THO, { reason: 'x', lines, photoIds: [ck] })).statusCode).toBe(400);
    expect((await post(app, `/v1/projects/${project.id}/change-orders`, THO, { reason: 'x', lines, photos: ['a'] })).statusCode).toBe(400);
  });
});
