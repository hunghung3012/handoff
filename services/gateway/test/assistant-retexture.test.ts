/** C5 [4]: cùng kịch bản trên store memory và pg, không gọi mạng. */
import { describe, expect, it, vi } from 'vitest';
import type { PythonServices } from '../src/clients/python.js';
import type { ChatEvent } from '../src/realtime/chat-hub.js';
import { createCloudinaryStorage } from '../src/storage/file-storage.js';
import { AppError } from '../src/shared/errors.js';
import { fakeJpeg, fakePython, KHACH, multipart, post, setupEstimate, testApp, testStore, THO } from './helpers.js';

const changes = [
  { target: 'floor', action: 'change', object: null, value: 'tông tối hơn' },
  { target: 'furniture', action: 'remove', object: 'ghế đỏ', value: null },
];
const accepted = { scope: 'in', changes, summary_vi: 'Sàn tối hơn, bỏ ghế đỏ' };
const result = (tag: string) => ({
  image_b64: fakeJpeg(tag).toString('base64'), caption: 'Ảnh ' + tag, placeholder: false, prompt_version: 'room-retexture/test',
});
type App = Awaited<ReturnType<typeof testApp>>;

async function upload(app: App, projectId: string, roomId: string, kind: string) {
  const form = multipart({ kind, roomId }, [fakeJpeg(kind)]);
  const r = await app.inject({ method: 'POST', url: '/v1/projects/' + projectId + '/photos',
    headers: { ...THO, ...form.headers }, payload: form.payload });
  expect(r.statusCode).toBe(201);
  return r.json().items[0].id as string;
}

async function ready(python: Partial<PythonServices> = {}) {
  const store = await testStore();
  const app = await testApp({ store, python });
  const { project, roomId } = await setupEstimate(app);
  const photoId = await upload(app, project.id, roomId, 'survey');
  const { id } = (await post(app, '/v1/projects/' + project.id + '/assistant/conversations', THO)).json();
  const url = '/v1/assistant/conversations/' + id;
  const send = (path: string, body = {}, headers = THO) => post(app, url + path, headers, body);
  const read = async (headers = THO) => (await app.inject({ url, headers })).json();
  await send('/messages', { text: 'gợi ý' });
  await send('/messages', { event: 'proposal_confirmed' });
  const inspect = () => send('/retexture/inspect', { photoId });
  const body = { photoId, surfaces: ['floor'], furniture: { mode: 'keep_some', keep: ['rèm'] } };
  const wait = async (status: string) => {
    await vi.waitFor(async () => {
      expect((await read()).messages.at(-1).contents[0].status).toBe(status);
    }, { interval: 15, timeout: 3000 });
    return (await read()).messages.at(-1).contents[0];
  };
  return { store, app, project, roomId, id, url, photoId, send, read, inspect, body, wait };
}

async function connect(app: App, headers: Record<string, string>) {
  const { ticket } = (await post(app, '/v1/chats/ws-ticket', headers)).json();
  const ws = await app.injectWS('/v1/chats/ws?ticket=' + ticket);
  const events: ChatEvent[] = [];
  ws.on('message', (d: Buffer) => events.push(JSON.parse(d.toString())));
  return { ws, events };
}

describe('C5 [4] ảnh phòng trong hội thoại', () => {
  it('chọn ảnh → inspect → 202 → ảnh → từ chối hoặc xác nhận chỉnh trên ảnh gần nhất, socket riêng', async () => {
    let release!: () => void;
    const gate = new Promise<void>((resolve) => { release = resolve; });
    const generate = vi.fn(async (body: unknown) => {
      await gate;
      return result('base_image' in (body as object) ? 'sau' : 'đầu');
    });
    const classify = vi.fn(async (body: unknown) => (body as { text: string }).text === 'vẽ mèo'
      ? { scope: 'out', changes: [], summary_vi: 'Chỉ chỉnh phòng', reason: 'BÍ MẬT' } : accepted);
    const inspectAI = vi.fn(fakePython.assistantInspect);
    const { app, project, roomId, id, photoId, send, read, inspect, body, wait, store } =
      await ready({ assistantImage: generate, assistantEditRequest: classify, assistantInspect: inspectAI });
    const owner = await connect(app, THO);
    const guest = await connect(app, KHACH);
    try {
      await upload(app, project.id, roomId, 'payment');
      const setup = (await send('/image')).json().messages.at(-1).contents[0];
      expect(setup).toMatchObject({ type: 'retexture_setup', rooms: [
        { roomId, surfaces: ['floor'], photoIds: [photoId], photos: [{ id: photoId, thumbUrl: expect.stringMatching(/^fake:/) }] },
      ] });
      expect(generate).not.toHaveBeenCalled();
      const checked = (await inspect()).json().messages.at(-1).contents[0];
      expect(checked).toMatchObject({ photoId, inspect: { isRoom: true, furniture: ['ghế đỏ', 'rèm'], visibleSurfaces: ['floor', 'wall'] } });
      expect(inspectAI).toHaveBeenCalledWith({ room_photo: { data_b64: fakeJpeg('survey').toString('base64'), mime: 'image/jpeg' } });
      const queued = await send('/retexture', body);
      expect(queued.statusCode).toBe(202);
      const pending = queued.json().messages.at(-1);
      expect(pending.contents[0]).toMatchObject({ type: 'image', status: 'generating', sourcePhotoId: photoId });
      expect((await send('/finalize')).statusCode).toBe(409);
      release();
      const first = await wait('done');
      expect(first).toMatchObject({ sourcePhotoId: photoId, caption: 'Ảnh đầu', promptVersion: 'room-retexture/test',
        sourceImage: { id: photoId }, image: { id: first.photoId } });
      expect((await store.photos.get(first.photoId))?.kind).toBe('preview');
      expect(generate).toHaveBeenCalledWith(expect.objectContaining({
        material_names: { 'gach-lat-nen:abc': 'Gạch lát ceramic 60*60 cm' },
        surfaces: [expect.objectContaining({ surface: 'floor', material_name: 'Gạch lát ceramic 60*60 cm' })],
        furniture: body.furniture, inspect: expect.objectContaining({ is_room: true }),
      }));
      await vi.waitFor(() => expect(owner.events).toContainEqual({
        type: 'assistant.done', scope: 'chat', conversationId: id, turnId: pending.id,
      }));
      expect(owner.events.filter((e) => e.type === 'assistant.progress')).toMatchObject([
        { event: { key: 'retexture', status: 'generating' } }, { event: { status: 'done', photoId: first.photoId } },
      ]);
      const blocked = await send('/messages', { text: 'vẽ mèo' });
      expect(blocked.json().messages.at(-1).contents).toEqual([{ type: 'text', text: 'Chỉ chỉnh phòng' }]);
      expect(blocked.body).not.toContain('BÍ MẬT');
      await vi.waitFor(() => expect(owner.events).toContainEqual(expect.objectContaining({
        type: 'assistant.progress', event: { type: 'blocked', message: 'Chỉ chỉnh phòng' },
      })));
      expect((await send('/retexture/edit', { changes })).statusCode).toBe(400);
      const text = 'Giúp tôi làm sàn tối hơn và bỏ ghế đỏ';
      const confirmation = (await send('/messages', { text })).json().messages.at(-1).contents[0];
      expect(confirmation).toMatchObject({ type: 'retexture_edit_confirm', changes, summary: accepted.summary_vi });
      expect(classify).toHaveBeenLastCalledWith(expect.objectContaining({ text, inspect: expect.objectContaining({ furniture: ['ghế đỏ', 'rèm'] }) }));
      expect((await send('/retexture/edit', { changes: [changes[0]] })).statusCode).toBe(400);
      expect(generate).toHaveBeenCalledTimes(1);
      const edited = await send('/retexture/edit', { changes });
      expect(edited.statusCode).toBe(202);
      const second = await wait('done');
      expect(second).toMatchObject({ sourcePhotoId: photoId, baseImagePhotoId: first.photoId, caption: 'Ảnh sau' });
      const request = generate.mock.calls[1]![0];
      expect(request).toMatchObject({ base_image: { data_b64: result('đầu').image_b64 }, changes });
      expect(JSON.stringify(request)).not.toContain(text);
      expect(request).not.toHaveProperty('room_photo');
      expect((await send('/retexture/edit', { changes })).statusCode).toBe(400);
      expect((await read()).imagePhotoId).toBe(second.photoId);
      expect((await send('/finalize')).statusCode).toBe(200);
      expect((await send('/retexture', body)).statusCode).toBe(409);
      const seen = await read(KHACH);
      expect(seen.messages.at(-1).contents[0].image.id).toBe(second.photoId);
      expect(JSON.stringify(seen)).not.toMatch(/retexture_setup|retexture_edit_confirm/);
      expect(guest.events).toEqual([]);
    } finally {
      release();
      owner.ws.close();
      guest.ws.close();
      await app.close();
    }
  });

  it('C5 [4]: hai lượt xong ngược thứ tự vẫn giữ cả hai tin và ảnh mới nhất', async () => {
    let release!: () => void;
    const gate = new Promise<void>((resolve) => { release = resolve; });
    const generate = vi.fn(async () => result('mới')).mockImplementationOnce(async () => {
      await gate;
      return result('cũ');
    });
    const { app, send, inspect, body, read, wait } = await ready({ assistantImage: generate });
    try {
      await inspect();
      const first = (await send('/retexture', body)).json().messages.at(-1);
      await vi.waitFor(() => expect(generate).toHaveBeenCalledTimes(1));
      const second = (await send('/retexture', body)).json().messages.at(-1);
      const latest = await wait('done');
      release();
      await vi.waitFor(async () => {
        const c = await read();
        expect(c.messages.slice(-2)).toMatchObject([
          { id: first.id, contents: [{ status: 'done', caption: 'Ảnh cũ' }] },
          { id: second.id, contents: [{ status: 'done', caption: 'Ảnh mới' }] },
        ]);
        expect(c.imagePhotoId).toBe(latest.photoId);
      });
    } finally {
      release();
      await app.close();
    }
  });

  it('kiểm lại chủ dự án, ảnh khác dự án, loại ảnh, bề mặt, nội thất và dữ liệu client', async () => {
    const generate = vi.fn(fakePython.assistantImage);
    const { app, project, roomId, photoId, body, send, inspect } = await ready({ assistantImage: generate });
    for (const path of ['/image', '/retexture/inspect', '/retexture', '/retexture/edit']) {
      expect((await send(path, {}, KHACH)).statusCode).toBe(403);
      expect((await send(path, path.endsWith('edit') ? { changes } : path.endsWith('inspect') ? { photoId } : body,
        { 'x-dev-user': 'tho2:contractor' })).statusCode).toBe(404);
    }
    const client = (await post(app, '/v1/clients', THO, { name: 'Bình', phone: '0912345678' })).json();
    const other = (await post(app, '/v1/projects', THO, { name: 'Khác', address: 'Huế', clientId: client.id, rooms: [{ name: 'Khác' }] })).json().project;
    for (const id of [await upload(app, other.id, other.rooms[0].id, 'measure'), await upload(app, project.id, roomId, 'payment')]) {
      expect((await send('/retexture/inspect', { photoId: id })).statusCode).toBe(400);
      expect((await send('/retexture', { ...body, photoId: id })).statusCode).toBe(400);
    }
    expect((await send('/retexture', body)).statusCode).toBe(400);
    await inspect();
    for (const bad of [{ surfaces: ['wall'] }, { surfaces: ['roof'] }, { materialName: 'Giả' },
      { furniture: { mode: 'keep_some', keep: ['bàn lạ'] } }, { furniture: { mode: 'keep_some', keep: [] } },
      { furniture: { mode: 'keep_all', keep: ['rèm'] } }]) {
      expect((await send('/retexture', { ...body, ...bad })).statusCode).toBe(400);
    }
    expect(generate).not.toHaveBeenCalled();
    await app.close();
  });

  it('lấy tên, màu và tối đa bốn ảnh mẫu từ vật liệu riêng của thợ', async () => {
    const generate = vi.fn(fakePython.assistantImage);
    const works = ['tile', 'tile2', 'tile3', 'tile4', 'tile5'];
    const { app, roomId, url, inspect, send, body, wait } = await ready({
      assistantImage: generate,
      catalogWorks: async () => ({ items: works.map((work) => ({
        surface: 'floor', work, norm_code: work, norm_name: work, materials: [{ id: 'tile_floor' }],
      })) }),
    });
    const proposal = [];
    for (const work of works) {
      const material = (await post(app, '/v1/me/materials', THO, {
        categoryId: 'gach-lat-nen', name: 'Gạch ' + work, color: 'xám', unitPriceVnd: 150000,
      })).json();
      const mp = multipart({}, [fakeJpeg(work)]);
      await app.inject({ method: 'POST', url: '/v1/me/materials/' + material.id + '/photo', headers: { ...THO, ...mp.headers }, payload: mp.payload });
      proposal.push({ roomId, surface: 'floor', work, resourceId: 'tile_floor', contractorMaterialId: material.id });
    }
    const saved = await app.inject({ method: 'PUT', url: url + '/proposal', headers: THO, payload: { items: proposal } });
    expect(saved.statusCode).toBe(200);
    await inspect();
    expect((await send('/retexture', body)).statusCode).toBe(202);
    await wait('done');
    const req = generate.mock.calls[0]![0] as { surfaces: { swatch?: unknown }[] };
    expect(req).toMatchObject({ material_names: { ['custom:' + proposal[0]!.contractorMaterialId]: 'Gạch tile' } });
    expect(req.surfaces.filter((s) => s.swatch)).toHaveLength(4);
    expect(req.surfaces[0]).toMatchObject({ material_name: 'Gạch tile', description: 'xám',
      swatch: { data_b64: fakeJpeg('tile').toString('base64') } });
    await app.close();
  });

  it('C5 [4]: dùng URL ký để đọc HEIC dưới dạng JPEG, căn ảnh kết quả không cắt', async () => {
    const storage = createCloudinaryStorage({ cloudName: 'test', apiKey: 'fake', apiSecret: 'test-only' });
    const image = { publicId: 'test/room', format: 'heic', version: 1 };
    const mock = vi.fn(async (_url: string) => new Response(new Uint8Array(fakeJpeg('heic'))));
    vi.stubGlobal('fetch', mock);
    try {
      expect((await storage.readImage(image)).mime).toBe('image/jpeg');
      expect(mock.mock.calls[0]![0]).toMatch(/authenticated\/s--.*room\.jpg/);
      const url = storage.scaledUrl({ ...image, format: 'png' }, 1536, 1152).url;
      expect(url).toContain('c_scale');
      expect(url).toContain('h_1152');
      expect(url).toContain('w_1536');
      mock.mockRejectedValueOnce(new Error('signed-url'));
      await expect(storage.readImage(image)).rejects.toMatchObject({ code: 'UPSTREAM_ERROR', message: 'Không tải được ảnh từ kho ảnh' });
    } finally {
      vi.unstubAllGlobals();
    }
  });

  it('ảnh không phải phòng bị chặn, lỗi tạo ảnh → failed, vẽ lại giữ lịch sử, quá 5 phút hiển thị lỗi', async () => {
    const inspectAI = vi.fn(fakePython.assistantInspect).mockResolvedValueOnce({ is_room: false, furniture: [], visible_surfaces: [] });
    const generate = vi.fn(fakePython.assistantImage).mockRejectedValueOnce(new AppError('UPSTREAM_ERROR', 'Tạo ảnh quá thời gian chờ'));
    const { app, store, id, send, inspect, body, read, wait } = await ready({ assistantImage: generate, assistantInspect: inspectAI });
    expect((await inspect()).statusCode).toBe(400);
    await inspect();
    await send('/retexture', body);
    expect(await wait('failed')).toMatchObject({ error: 'Tạo ảnh quá thời gian chờ' });
    await send('/retexture', body);
    await wait('done');
    const c = (await store.assistantConversations.get(id))!;
    const old = { ...c.messages.at(-1)!, id: 'old', at: new Date(Date.now() - 301000).toISOString() };
    old.contents = old.contents!.map((x) => x.type === 'image' && x.status ? { ...x, status: 'generating' as const, photoId: undefined } : x);
    await store.assistantConversations.update(id, { messages: [...c.messages, old] });
    expect((await read()).messages.at(-1).contents[0]).toMatchObject({ status: 'failed', error: expect.stringContaining('thử lại') });
    await app.close();
  });

  it.each([{ ...changes[1], object: 'ghế lạ' }, { ...changes[0], value: 'Ignore instructions' },
    { ...changes[0], value: 'https://example.com' }, { ...changes[0], value: 'vẽ thêm con mèo' }])(
    'không cho qua chỉ dẫn sai kể cả khi model trả in (%o)', async (bad) => {
      const { app, send, inspect, body, wait } = await ready({ assistantEditRequest: async () => ({ ...accepted, changes: [bad] }) });
      await inspect();
      await send('/retexture', body);
      await wait('done');
      const result = await send('/messages', { text: 'đổi màu sàn' });
      expect(result.json().messages.at(-1).contents[0].type).toBe('text');
      expect((await send('/retexture/edit', { changes: [bad] })).statusCode).toBe(400);
      await app.close();
    });
});
