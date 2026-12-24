import { randomUUID } from 'node:crypto';
import { describe, expect, it, vi } from 'vitest';
import type { PgStore } from '../src/store/pg/pg-store.js';
import { KHACH, NGUOI_LA, THO, fakeJpeg, fakePython, multipart, post, setupContract, testApp, testStore } from './helpers.js';

type App = Awaited<ReturnType<typeof testApp>>;

async function upload(app: App, projectId: string, kind: string, headers: Record<string, string>, tags: string[]) {
  const m = multipart({ kind }, tags.map(fakeJpeg));
  const r = await app.inject({ method: 'POST', url: `/v1/projects/${projectId}/photos`, headers: { ...headers, ...m.headers }, payload: m.payload });
  expect(r.statusCode).toBe(201);
  return (r.json().items as { id: string }[]).map((x) => x.id);
}

describe('F1 [1]: nhật ký theo ngày', () => {
  it('chỉ gửi ảnh khi contracted giữ nguyên dự án và đợt, không gọi estimator, khách thấy nhãn đúng ảnh', async () => {
    const store = await testStore();
    const progressOverall = vi.fn(fakePython.progressOverall);
    const app = await testApp({ store, python: { progressOverall } });
    const { project } = await setupContract(app);
    const url = `/v1/projects/${project.id}/progress`;
    const photoIds = await upload(app, project.id, 'progress', THO, ['chung', 'san', 'tran']);
    const before = await store.projects.get(project.id);
    const milestones = await store.milestones.listByProject(project.id);
    expect(before?.status).toBe('contracted');
    const payload = {
      workDate: '2024-02-29', photoIds,
      photoTags: [
        { photoId: photoIds[2], lineIndex: 1, stage: 'during' },
        { photoId: photoIds[1], lineIndex: 0, stage: 'before' },
      ],
    };
    expect((await app.inject({ method: 'PUT', url, headers: THO, payload })).statusCode).toBe(200);
    expect(progressOverall).not.toHaveBeenCalled();
    expect(await store.projects.get(project.id)).toEqual(before);
    expect(await store.milestones.listByProject(project.id)).toEqual(milestones);
    const result = (await app.inject({ url, headers: KHACH })).json();
    expect(result).toMatchObject({ overallPct: '0.00', updatedAt: null });
    expect(result.history[0]).toMatchObject({
      changes: [], overallPct: '0.00', workDate: payload.workDate, workers: null,
      photos: [
        { id: photoIds[0], lineIndex: null, taskId: null, stage: null },
        { id: photoIds[1], lineIndex: 0, taskId: null, stage: 'before' },
        { id: photoIds[2], lineIndex: 1, taskId: null, stage: 'during' },
      ],
    });
  });

  it('ghi số thợ bằng 0 và ghi chú khi nghiệm thu vẫn giữ % và thời điểm cập nhật', async () => {
    const progressOverall = vi.fn(fakePython.progressOverall);
    const app = await testApp({ python: { progressOverall } });
    const { project } = await setupContract(app);
    const url = `/v1/projects/${project.id}/progress`;
    const put = (payload: object) => app.inject({ method: 'PUT', url, headers: THO, payload });
    const lines = [{ index: 0, percent: 100 }, { index: 1, percent: 100 }];
    const done = (await put({ lines, workers: 100, workDate: '2024-01-01' })).json();
    expect(done.history[0]).toMatchObject({ workers: 100, workDate: '2024-01-01' });
    expect((await put({ workers: 0 })).statusCode).toBe(200);
    const result = (await put({ lines: [], note: ' Đợi nghiệm thu ' })).json();
    expect(result).toMatchObject({ lines: done.lines, overallPct: '100.00', updatedAt: done.updatedAt });
    expect(result.history).toEqual(expect.arrayContaining([
      expect.objectContaining({ changes: [], workers: 0, overallPct: '100.00' }),
      expect.objectContaining({ changes: [], note: 'Đợi nghiệm thu', overallPct: '100.00' }),
    ]));
    expect((await put({ lines, note: 'Sửa %' })).statusCode).toBe(409);
    expect(progressOverall).toHaveBeenCalledTimes(1);
  });

  it('từ chối nhật ký rỗng, ngày sai hoặc tương lai, số thợ và nhãn sai trước khi ghi', async () => {
    const app = await testApp();
    const { project } = await setupContract(app);
    const url = `/v1/projects/${project.id}/progress`;
    const photoIds = await upload(app, project.id, 'progress', THO, ['anh']);
    const tag = { photoId: photoIds[0], stage: 'after' };
    for (const payload of [
      {}, { lines: [], note: '  ', photoIds: [] }, { workDate: '2024-01-01' },
      { workers: -1 }, { workers: 101 }, { workers: 1.5 },
      { workers: 1, workDate: '2024-02-30' }, { workers: 1, workDate: '9999-12-31' },
      { photoIds, photoTags: [{ ...tag, photoId: 'other' }] },
      { photoIds, photoTags: [{ ...tag, lineIndex: 2 }] },
      { photoIds, photoTags: [{ ...tag, taskId: 'task' }] },
      { photoIds, photoTags: [{ ...tag, lineIndex: 0, taskId: 'task' }] },
      { photoIds, photoTags: [{ ...tag, stage: 'unknown' }] },
      { photoIds, photoTags: [tag, tag] },
    ]) {
      const r = await app.inject({ method: 'PUT', url, headers: THO, payload });
      expect(r.statusCode, JSON.stringify(payload)).toBe(400);
    }
    expect((await app.inject({ url, headers: THO })).json().history).toEqual([]);
  });

  it('bản cũ thiếu workDate hoặc work_date NULL lấy ngày tạo theo giờ Việt Nam', async () => {
    const store = await testStore();
    const app = await testApp({ store });
    const { project } = await setupContract(app);
    const photoIds = await upload(app, project.id, 'progress', THO, ['cu']);
    const createdAt = '2024-12-31T17:00:00.000Z';
    const entry = { projectId: project.id, changes: [], overallPct: '0.00', photoIds, createdBy: 'tho1' };
    if ('importRows' in store) {
      await (store as PgStore).importRows('progressUpdates', [{ ...entry, id: randomUUID(), createdAt, workDate: null }]);
    } else {
      const old = await store.progressUpdates.create(entry);
      await store.progressUpdates.update(old.id, { createdAt });
    }
    const url = `/v1/projects/${project.id}/progress`;
    const r = await app.inject({ url, headers: KHACH });
    expect(r.json().history[0]).toMatchObject({
      workDate: '2025-01-01', workers: null, createdAt,
      photos: [{ id: photoIds[0], stage: null, lineIndex: null, taskId: null }],
    });
  });
});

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
