import { describe, expect, it } from 'vitest';
import type { PythonServices } from '../src/clients/python.js';
import { aggregateFindings, progressOf, STALE_MS } from '../src/modules/room-conditions/room-conditions.logic.js';
import type { RoomConditionPhoto } from '../src/store/types.js';
import { fakeJpeg, KHACH, multipart, post, setupProject, testApp, THO } from './helpers.js';

type App = Awaited<ReturnType<typeof testApp>>;

/** Kết quả vision giả theo nội dung ảnh: tag chứa 'nut' → nứt nhỏ ở 2 ô, 'am' → ẩm cả ảnh, 'hong' → vision lỗi. */
function fakeWall(calls: string[] = []): Partial<PythonServices> {
  return {
    wallCondition: async ({ photo }) => {
      calls.push(photo);
      if (photo.includes('fail')) throw new Error('vision trả 503');
      const finding = (label: string, label_vi: string, p: number, tiles: number[][]) => ({
        label, label_vi, max_confidence: p, whole_image: tiles.length === 0, tiles,
      });
      const findings = [];
      if (photo.includes('nut')) findings.push(finding('Minor_Crack', 'Nứt nhỏ', 0.91, [[0, 1], [1, 1]]));
      if (photo.includes('am')) findings.push(finding('Dampness', 'Ẩm, thấm nước', 0.78, []));
      return {
        mode: 'vit', model: 'vit_b_16@test', width: 800, height: 600, grid: 3,
        overall: [{ label: findings[0]?.label ?? 'Normal', label_vi: 'x', p: 0.8 }], overall_uncertain: false,
        tiles: [{ row: 0, col: 1, box: [0.33, 0, 0.67, 0.33], label: 'Minor_Crack', label_vi: 'Nứt nhỏ', confidence: 0.91, uncertain: false }],
        findings, notes: [],
      };
    },
  };
}

/** Ảnh khảo sát giả; FakeStorage đặt publicId theo sha → URL ký chứa sha, nên mã hoá tag vào nội dung + tra lại. */
async function uploadSurvey(app: App, projectId: string, roomId: string | undefined, tags: string[]) {
  const ids: string[] = [];
  for (const t of tags) {
    const m = multipart({ kind: 'survey', ...(roomId ? { roomId } : {}) }, [fakeJpeg(t)]);
    const r = await app.inject({ method: 'POST', url: `/v1/projects/${projectId}/photos`, headers: { ...THO, ...m.headers }, payload: m.payload });
    ids.push(r.json().items[0].id);
  }
  return ids;
}

async function waitIdle(app: App, projectId: string, roomId: string) {
  for (let i = 0; i < 100; i++) {
    const v = (await app.inject({ url: `/v1/projects/${projectId}/rooms/${roomId}/condition`, headers: THO })).json();
    if (!v.progress.running) return v;
    await new Promise((r) => setTimeout(r, 5));
  }
  throw new Error('chưa phân tích xong');
}

/**
 * Vision nhận URL ký của ảnh gốc (fake://handoff/projects/.../<sha>?sig=...). Để giả kết quả theo ảnh,
 * thay URL bằng tag ảnh: test ghi map sha → tag qua tra photo, đơn giản hơn là tag nằm trong nội dung.
 */
async function appWithTags(calls: string[] = [], aiContexts: unknown[] = []) {
  const tagBySha = new Map<string, string>();
  const { createHash } = await import('node:crypto');
  const base = fakeWall(calls);
  const app = await testApp({
    python: {
      wallCondition: async (b) => {
        const sha = [...tagBySha.keys()].find((s) => b.photo.includes(s));
        return base.wallCondition!({ ...b, photo: sha ? tagBySha.get(sha)! : b.photo });
      },
      assistantChat: async (body) => {
        aiContexts.push((body as { context: unknown }).context);
        return { stage: 'gather', message: 'ok', questions: [], observations: null, dropped: [], proposal: null,
          prompt_version: 'material-advisor/test', model: 'fake:1' };
      },
    },
  });
  /** Ảnh có nội dung fakeJpeg(t) → vision giả xử lý như tag `as` (mặc định chính t). */
  const tag = (t: string, as = t) => tagBySha.set(createHash('sha256').update(fakeJpeg(t)).digest('hex'), as);
  return { app, tag };
}

describe('B6: tình trạng khu vực từ ảnh tường', () => {
  it('thêm ảnh → % tiến độ → lỗi gộp theo khu vực, mặc định tick → bỏ tick → xác nhận', async () => {
    const calls: string[] = [];
    const { app, tag } = await appWithTags(calls);
    const { project } = await setupProject(app);
    const roomId = project.rooms[0]!.id;
    ['anh-nut-1', 'anh-nut-am-2', 'anh-sach-3'].forEach((t) => tag(t));

    // Chưa có ảnh: thẻ ngoài không có khu vực nào.
    expect((await app.inject({ url: `/v1/projects/${project.id}/room-conditions`, headers: THO })).json().items).toEqual([]);

    const ids = await uploadSurvey(app, project.id, roomId, ['anh-nut-1', 'anh-nut-am-2', 'anh-sach-3']);
    const r = await post(app, `/v1/projects/${project.id}/rooms/${roomId}/condition/photos`, THO, { photoIds: ids });
    expect(r.statusCode).toBe(202);
    expect(r.json().progress).toMatchObject({ batchTotal: 3, running: true });
    expect(r.json().photos).toHaveLength(3);

    const v = await waitIdle(app, project.id, roomId);
    expect(v.photos.map((p: { error?: string }) => p.error)).toEqual([undefined, undefined, undefined]);
    expect(calls).toHaveLength(3);
    expect(v.progress).toEqual({ batchTotal: 3, batchDone: 3, batchFailed: 0, percent: 100, running: false });
    expect(v.findings.map((f: { label: string }) => f.label)).toEqual(['Minor_Crack', 'Dampness']);
    expect(v.findings[0]).toMatchObject({ checked: true, photoCount: 2, regionCount: 4, maxConfidence: 0.91 });
    expect(v.findings[1]).toMatchObject({ checked: true, photoCount: 1, regionCount: 1 });
    expect(v.needsConfirm).toBe(true);
    expect(v.photos[0]).toMatchObject({ status: 'done', width: 800, tiles: [{ label: 'Minor_Crack' }] });
    expect(v.photos[0].thumbUrl).toMatch(/^fake:\/\//);

    const list = (await app.inject({ url: `/v1/projects/${project.id}/room-conditions`, headers: THO })).json().items;
    expect(list).toHaveLength(1);
    expect(list[0]).toMatchObject({ roomId, roomName: 'Phòng ngủ', photoCount: 3, progress: { percent: 100 } });
    expect(list[0].thumbs).toHaveLength(3);

    const unt = await app.inject({
      method: 'PATCH', url: `/v1/projects/${project.id}/rooms/${roomId}/condition/findings`, headers: THO,
      payload: { label: 'Dampness', checked: false },
    });
    expect(unt.json().findings[1]).toMatchObject({ label: 'Dampness', checked: false });
    const bad = await app.inject({
      method: 'PATCH', url: `/v1/projects/${project.id}/rooms/${roomId}/condition/findings`, headers: THO,
      payload: { label: 'Normal', checked: false },
    });
    expect(bad.statusCode).toBe(400);

    const c = await post(app, `/v1/projects/${project.id}/rooms/${roomId}/condition/confirm`, THO);
    expect(c.json()).toMatchObject({ needsConfirm: false });
    expect(c.json().confirmedAt).toBeTruthy();
  });

  it('thêm ảnh sau khi xác nhận: gộp vào, giữ tick, phải xác nhận lại; ảnh trùng bị bỏ qua', async () => {
    const { app, tag } = await appWithTags();
    const { project } = await setupProject(app);
    const roomId = project.rooms[0]!.id;
    ['a-nut', 'b-am'].forEach((t) => tag(t));
    const [a] = await uploadSurvey(app, project.id, roomId, ['a-nut']);
    await post(app, `/v1/projects/${project.id}/rooms/${roomId}/condition/photos`, THO, { photoIds: [a] });
    await waitIdle(app, project.id, roomId);
    await app.inject({
      method: 'PATCH', url: `/v1/projects/${project.id}/rooms/${roomId}/condition/findings`, headers: THO,
      payload: { label: 'Minor_Crack', checked: false },
    });
    await post(app, `/v1/projects/${project.id}/rooms/${roomId}/condition/confirm`, THO);

    const dup = await post(app, `/v1/projects/${project.id}/rooms/${roomId}/condition/photos`, THO, { photoIds: [a] });
    expect(dup.statusCode).toBe(400);

    // Ảnh chưa gắn khu vực → gắn vào khu vực này.
    const [b] = await uploadSurvey(app, project.id, undefined, ['b-am']);
    const r = await post(app, `/v1/projects/${project.id}/rooms/${roomId}/condition/photos`, THO, { photoIds: [b] });
    expect(r.json()).toMatchObject({ confirmedAt: null, progress: { batchTotal: 1 } });
    const v = await waitIdle(app, project.id, roomId);
    expect(v.photoCount).toBe(2);
    expect(v.findings.find((f: { label: string }) => f.label === 'Minor_Crack').checked).toBe(false);
    expect(v.findings.find((f: { label: string }) => f.label === 'Dampness').checked).toBe(true);
    expect(v.needsConfirm).toBe(true);
    const ph = (await app.inject({ url: `/v1/projects/${project.id}/photos?kind=survey`, headers: THO })).json().items;
    expect(ph.every((x: { roomId?: string }) => x.roomId === roomId)).toBe(true);
  });

  it('ảnh lỗi → thử lại; bỏ ảnh → không tính lỗi; xác nhận khi chưa có ảnh xong bị từ chối', async () => {
    const { app, tag } = await appWithTags();
    const { project } = await setupProject(app);
    const roomId = project.rooms[0]!.id;
    expect((await post(app, `/v1/projects/${project.id}/rooms/${roomId}/condition/confirm`, THO)).statusCode).toBe(400);

    tag('x', 'fail');
    const [id] = await uploadSurvey(app, project.id, roomId, ['x']);
    await post(app, `/v1/projects/${project.id}/rooms/${roomId}/condition/photos`, THO, { photoIds: [id] });
    let v = await waitIdle(app, project.id, roomId);
    expect(v.photos[0]).toMatchObject({ status: 'failed', error: 'vision trả 503' });
    expect(v.progress).toMatchObject({ batchFailed: 1, percent: 100, running: false });
    expect((await post(app, `/v1/projects/${project.id}/rooms/${roomId}/condition/confirm`, THO)).statusCode).toBe(400);

    tag('x', 'x-nut');
    const rec = v.photos[0].id;
    expect((await post(app, `/v1/room-condition-photos/${rec}/retry`, THO)).statusCode).toBe(202);
    v = await waitIdle(app, project.id, roomId);
    expect(v.photos[0].status).toBe('done');
    expect(v.findings[0].label).toBe('Minor_Crack');
    // Ảnh đã xong không "thử lại" được.
    expect((await post(app, `/v1/room-condition-photos/${rec}/retry`, THO)).statusCode).toBe(409);

    const rm = await post(app, `/v1/room-condition-photos/${rec}/remove`, THO);
    expect(rm.json()).toMatchObject({ photoCount: 0, findings: [] });
    expect((await app.inject({ url: `/v1/projects/${project.id}/room-conditions`, headers: THO })).json().items).toEqual([]);
    expect((await post(app, `/v1/room-condition-photos/${rec}/retry`, THO)).statusCode).toBe(404);
  });

  it('chỉ thợ chủ dự án; ảnh khác loại / khác khu vực bị từ chối', async () => {
    const { app } = await appWithTags();
    const { project } = await setupProject(app);
    const roomId = project.rooms[0]!.id;
    const room2 = (await post(app, `/v1/projects/${project.id}/rooms`, THO, { name: 'Bếp' })).json().id as string;
    const [other] = await uploadSurvey(app, project.id, room2, ['bep']);
    const r = await post(app, `/v1/projects/${project.id}/rooms/${roomId}/condition/photos`, THO, { photoIds: [other] });
    expect(r.statusCode).toBe(400);
    expect(r.json().error.message).toContain('khu vực khác');

    const m = multipart({ kind: 'progress', roomId }, [fakeJpeg('tien-do')]);
    const prog = (await app.inject({ method: 'POST', url: `/v1/projects/${project.id}/photos`, headers: { ...THO, ...m.headers }, payload: m.payload })).json().items[0].id;
    expect((await post(app, `/v1/projects/${project.id}/rooms/${roomId}/condition/photos`, THO, { photoIds: [prog] })).statusCode).toBe(400);

    expect((await app.inject({ url: `/v1/projects/${project.id}/room-conditions`, headers: KHACH })).statusCode).toBe(403);
    expect((await app.inject({ url: `/v1/projects/${project.id}/rooms/nope/condition`, headers: THO })).statusCode).toBe(404);
  });
});

describe('B6: AI dự toán đọc tình trạng khu vực', () => {
  it('chỉ khi đã xác nhận, chỉ lỗi còn tick', async () => {
    const ctxs: { rooms: { id: string; condition?: { defects: { label: string }[] } }[] }[] = [];
    const { app, tag } = await appWithTags([], ctxs);
    const { project } = await setupProject(app);
    const roomId = project.rooms[0]!.id;
    tag('k-nut-am');
    const [id] = await uploadSurvey(app, project.id, roomId, ['k-nut-am']);
    await post(app, `/v1/projects/${project.id}/rooms/${roomId}/condition/photos`, THO, { photoIds: [id] });
    await waitIdle(app, project.id, roomId);
    const conv = (await post(app, `/v1/projects/${project.id}/assistant/conversations`, THO, { title: 'x' })).json().id;
    const ask = () => post(app, `/v1/assistant/conversations/${conv}/messages`, THO, { text: 'gợi ý' });

    await ask();
    expect(ctxs.at(-1)!.rooms[0]!.condition).toBeUndefined(); // chưa xác nhận

    await app.inject({
      method: 'PATCH', url: `/v1/projects/${project.id}/rooms/${roomId}/condition/findings`, headers: THO,
      payload: { label: 'Dampness', checked: false },
    });
    await post(app, `/v1/projects/${project.id}/rooms/${roomId}/condition/confirm`, THO);
    await ask();
    const c = ctxs.at(-1)!.rooms[0]!.condition!;
    expect(c).toMatchObject({ photos: 1, defects: [{ label: 'Minor_Crack', name: 'Nứt nhỏ', photos: 1, regions: 2, max_confidence: 0.91 }] });
    expect(c.defects).toHaveLength(1);
  });
});

describe('B6: phần thuần (gộp lỗi, tiến độ)', () => {
  const rec = (x: Partial<RoomConditionPhoto>): RoomConditionPhoto => ({
    id: x.id ?? 'r', projectId: 'p', roomId: 'k', conditionId: 'c', photoId: 'ph', batchId: 'b1', status: 'done',
    createdBy: 'u', createdAt: '2026-12-17T00:00:00.000Z', ...x,
  });

  it('% tiến độ tính trên lượt mới nhất; processing quá 15 phút coi là lỗi', () => {
    const now = Date.parse('2026-12-17T01:00:00.000Z');
    const ps = [
      rec({ id: '1', batchId: 'b1', createdAt: '2026-12-17T00:00:00.000Z' }),
      rec({ id: '2', batchId: 'b2', createdAt: '2026-12-17T00:59:00.000Z', status: 'done' }),
      rec({ id: '3', batchId: 'b2', createdAt: '2026-12-17T00:59:01.000Z', status: 'processing' }),
    ];
    expect(progressOf(ps, now)).toEqual({ batchTotal: 2, batchDone: 1, batchFailed: 0, percent: 50, running: true });
    expect(progressOf(ps, now + STALE_MS + 60_000)).toMatchObject({ batchFailed: 1, percent: 100, running: false });
  });

  it('gộp: bỏ ảnh đã bỏ / chưa xong, tick theo loại, xếp % giảm dần', () => {
    const f = (label: string, p: number, tiles: number[][] = []) => ({ label, labelVi: label, maxConfidence: p, wholeImage: !tiles.length, tiles });
    const result = (findings: ReturnType<typeof f>[]) => ({
      mode: 'vit', model: null, width: 1, height: 1, grid: 3, overall: [], overallUncertain: false, tiles: [], findings, notes: [],
    });
    const out = aggregateFindings({ uncheckedLabels: ['Stain'] }, [
      rec({ id: 'a', result: result([f('Stain', 0.7), f('Algae', 0.95, [[0, 0]])]) }),
      rec({ id: 'b', result: result([f('Stain', 0.8, [[1, 1], [2, 2]])]) }),
      rec({ id: 'c', removedAt: '2026-12-17T00:00:00.000Z', result: result([f('Peeling', 0.99)]) }),
      rec({ id: 'd', status: 'processing' }),
    ]);
    expect(out).toEqual([
      { label: 'Algae', labelVi: 'Algae', checked: true, photoCount: 1, regionCount: 1, maxConfidence: 0.95, photoIds: ['a'] },
      { label: 'Stain', labelVi: 'Stain', checked: false, photoCount: 2, regionCount: 3, maxConfidence: 0.8, photoIds: ['a', 'b'] },
    ]);
  });
});
