import { randomUUID } from 'node:crypto';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { describe, expect, it, vi } from 'vitest';
import { buildApp } from '../src/app.js';
import type { PythonServices } from '../src/clients/python.js';
import { loadConfig } from '../src/config.js';
import { createMemoryChatHub, type ChatEvent } from '../src/realtime/chat-hub.js';
import { AppError } from '../src/shared/errors.js';
import { createFakeStorage } from '../src/storage/file-storage.js';
import { createMemoryStore } from '../src/store/memory-store.js';
import { migrate } from '../src/store/pg/migrations.js';
import { createPgStore, dropSchema } from '../src/store/pg/pg-store.js';
import { fakeGeo, fakePython, fakeVerifier, KHACH, testStore, THO } from './helpers.js';

const base = '/v1/me/materials/imports';
const other = { 'x-dev-user': 'tho2:contractor' };
const doc = { kind: 'xlsx', truncated: false, sheets: [{ name: 'BG', rows: [['Gạch', '12500']] }] };
const legacy = {
  contractorId: 'tho1', mode: 'ai' as const, filename: 'cu.xlsx', fileSha256: 'abc', status: 'open' as const,
  rows: [], ready: false, errors: [], messages: [], document: doc,
};

function gate() {
  let release!: () => void;
  const wait = new Promise<void>((resolve) => { release = resolve; });
  return { wait, release };
}

/** C6 [1]: dùng cùng fake Cloudinary và hub cho bộ test RAM và Postgres. */
async function setup(python: Partial<PythonServices> = {}, env: Record<string, string> = {}) {
  const store = await testStore();
  const files = createFakeStorage();
  const chatHub = createMemoryChatHub();
  const events: ChatEvent[] = [];
  const others: ChatEvent[] = [];
  chatHub.attach('tho1', (e) => events.push(e));
  chatHub.attach('tho2', (e) => others.push(e));
  const app = await buildApp({
    config: loadConfig(env), verifier: fakeVerifier, geo: fakeGeo, store, files, chatHub,
    python: { ...fakePython, materialImportExtract: async () => doc, ...python },
  });
  const empty = await app.inject({ method: 'POST', url: base, headers: THO });
  expect(empty.statusCode).toBe(201);
  expect(empty.json()).toEqual({ id: expect.any(String) });
  const id = empty.json().id as string;
  const path = `${base}/${id}`;
  const url = `${path}/files`;
  const get = (url: string, headers = THO) => app.inject({ url, headers });
  const remove = (fileId: string, headers = THO) => app.inject({ method: 'DELETE', url: `${url}/${fileId}`, headers });
  function upload(names: string[], headers = THO, content = 'data') {
    const boundary = '----import-test';
    const parts = names.map((name) =>
      `--${boundary}\r\nContent-Disposition: form-data; name="files"; filename="${name}"\r\nContent-Type: application/octet-stream\r\n\r\n${content}\r\n`);
    return app.inject({
      method: 'POST', url, headers: { ...headers, 'content-type': `multipart/form-data; boundary=${boundary}` },
      payload: Buffer.from(parts.join('') + `--${boundary}--\r\n`),
    });
  }
  const done = () => events.filter((e) => e.type === 'assistant.done').length;
  const message = (text: string) => app.inject({ method: 'POST', url: path + '/messages', headers: THO, payload: { text } });
  return { app, store, files, id, path, url, get, remove, upload, events, others, done, message };
}

describe('C6 [3] lượt chat và lượt nền của phiên nhập', () => {
  const hint = 'Anh/chị có thể tải lên file Excel, CSV, PDF hoặc ảnh chụp bảng giá để tôi hỗ trợ nhập vật liệu.';
  const refusal = 'Mình chỉ hỗ trợ về vật liệu và nhập bảng giá vật liệu.';
  const mapping = { sheet: 'BG', first_row: 1, columns: { name: 0, unit_price: 1 }, category_id: 'gach-lat-nen' };
  const reply = {
    message: 'Đã đọc bảng', questions: [], dropped: [], ready: true, scope: 'in',
    mappings: [mapping], patches: [{ ref: 'BG!R1', field: 'brand', value: 'A' }], excluded: [],
    prompt_version: 'material-import/test', model: 'fake',
  };

  it('chưa tải file vẫn chat và lưu gợi ý tải, bỏ qua bảng kể cả khi AI trả mappings', async () => {
    const apply = vi.fn(fakePython.materialImportApply);
    const answer = 'Sơn dùng đơn vị lít. ' + hint;
    const ai = vi.fn<PythonServices['assistantMaterialImportStream']>(async (_, emit) => {
      emit({ type: 'text', delta: 'Sơn dùng đơn vị lít.' });
      return { ...reply, message: answer };
    });
    const { app, id, message, events, others, store, get, path } = await setup({
      assistantMaterialImportStream: ai, materialImportApply: apply,
    });
    const question = 'Sơn dùng đơn vị nào?';
    const r = await message(question);
    expect(r.statusCode).toBe(200);
    expect(r.json()).toMatchObject({
      ready: false, rows: [], hasSource: false, stats: { total: 0, ok: 0 },
      messages: [{ role: 'user', text: question }, { role: 'assistant', text: answer }],
    });
    expect((await get(path)).json().messages).toEqual(r.json().messages);
    expect(ai.mock.calls[0]![0]).toMatchObject({ text: question, history: [], document: { kind: 'empty', sheets: [] }, new_files: [] });
    expect((await store.materialImports.get(id))?.aiState).toBeUndefined();
    expect(apply).not.toHaveBeenCalled();
    expect(events).toMatchObject([
      { type: 'assistant.progress', scope: 'import', importId: id, event: { type: 'text' } },
      { type: 'assistant.done', scope: 'import', importId: id },
    ]);
    expect(others).toEqual([]);
    await app.close();
  });

  it('tải thêm giữa cuộc trò chuyện: lượt nền nhận lịch sử và toàn bộ bảng, chỉ báo file mới đúng một lần', async () => {
    const ai = vi.fn(fakePython.assistantMaterialImport);
    const { app, id, message, upload, remove, done, events, get, path } = await setup({ assistantMaterialImport: ai });
    await message('Cần chuẩn bị gì?');
    const [a] = (await upload(['a.csv'])).json().items;
    await vi.waitFor(() => expect(done()).toBe(2));
    expect(ai.mock.calls[1]![0]).toMatchObject({
      event: 'start', new_files: [{ file_id: a.id, file_name: a.name }],
      history: [{ role: 'user', text: 'Cần chuẩn bị gì?' }, { role: 'assistant' }],
    });
    events.length = 0;
    const [b] = (await upload(['b.pdf'])).json().items;
    await vi.waitFor(() => expect(done()).toBe(1));
    const merged = { kind: 'merged', sheets: [{ file_id: a.id, name: '[1] BG' }, { file_id: b.id, name: '[2] BG' }] };
    expect(ai.mock.calls[2]![0]).toMatchObject({
      event: 'start', document: merged, new_files: [{ file_id: b.id, file_name: b.name }],
    });
    expect(events.map((e) => e.type === 'import.file' ? e.file.status : e.type === 'assistant.progress' ? e.event.key ?? e.event.block : e.type))
      .toEqual(['uploaded', 'extracting', 'ready', 'read', 'import_table', 'read', 'apply', 'apply', 'assistant.done']);
    const progress = events.filter((e) => e.type === 'assistant.progress');
    expect(progress.map((e) => e.seq)).toEqual([1, 2, 3, 4, 5]);
    expect(events.at(-1)).toMatchObject({ scope: 'import', importId: id, turnId: progress[0]!.turnId });
    expect((await get(path)).json().messages).toHaveLength(4);
    await message('Kiểm tra lại');
    expect(ai.mock.calls[3]![0]).toMatchObject({ document: merged, new_files: [], text: 'Kiểm tra lại' });
    await remove(b.id);
    await vi.waitFor(() => expect(done()).toBe(3));
    expect(ai.mock.calls[4]![0]).toMatchObject({ new_files: [], document: { sheets: [{ file_id: a.id }] } });
    await app.close();
  });

  it('lượt nền bị chặn vẫn báo xong, lượt chat kế tiếp nhận lại file chưa xử lý', async () => {
    const apply = vi.fn(fakePython.materialImportApply);
    const ai = vi.fn<PythonServices['assistantMaterialImportStream']>()
      .mockImplementationOnce(async (_, emit) => {
        emit({ type: 'thinking', delta: 'Đang đọc' });
        emit({ type: 'blocked', message: refusal });
        return { ...reply, scope: 'out', message: refusal };
      })
      .mockResolvedValue({ ...reply, message: 'Tôi đã nhận thêm file a.csv.' });
    const { app, upload, done, events, get, path, message } = await setup({
      assistantMaterialImportStream: ai, materialImportApply: apply,
    });
    const [file] = (await upload(['a.csv'])).json().items;
    await vi.waitFor(() => expect(done()).toBe(1));
    expect(events.slice(-3)).toMatchObject([
      { type: 'assistant.progress', event: { type: 'thinking' } },
      { type: 'assistant.progress', event: { type: 'blocked', message: refusal } },
      { type: 'assistant.done' },
    ]);
    expect(apply).not.toHaveBeenCalled();
    expect((await get(path)).json()).toMatchObject({ messages: [{ role: 'assistant', text: refusal }], rows: [], ready: false });
    expect((await message('Ghép lại bảng')).json().rows).toHaveLength(1);
    expect(ai.mock.calls[1]![0]).toMatchObject({
      new_files: [{ file_id: file.id, file_name: file.name }], mappings: [], patches: [], excluded: [],
    });
    expect(apply).toHaveBeenCalledOnce();
    await app.close();
  });

  it.each(['final', 'blocked'])('từ chối qua %s: lưu lời cuối, giữ nguyên cách ghép và bảng, không lưu suy nghĩ', async (kind) => {
    const apply = vi.fn(fakePython.materialImportApply);
    const { app, store, id, upload, done, message, events, others } = await setup({
      materialImportApply: apply,
      assistantMaterialImportStream: async (body, emit) => {
        if (!('text' in (body as object))) return reply;
        if (kind === 'blocked') {
          emit({ type: 'thinking', delta: 'Suy nghĩ tạm' });
          emit({ type: 'blocked', message: refusal });
        }
        return { ...reply, scope: kind === 'final' ? 'out' : undefined, message: refusal,
          mappings: [], patches: [], excluded: ['BG!R1'], questions: [{ text: 'Bỏ qua' }] };
      },
    });
    await upload(['a.csv']);
    await vi.waitFor(() => expect(done()).toBe(1));
    const before = await store.materialImports.get(id);
    expect(before?.rows).toHaveLength(1);
    events.length = 0;
    const res = await message('Kể chuyện cười');
    expect(res.statusCode).toBe(200);
    expect(res.json().messages.at(-1)).toEqual({ role: 'assistant', text: refusal, at: expect.any(String) });
    const after = await store.materialImports.get(id);
    expect(after?.aiState).toEqual(before?.aiState);
    expect(after?.rows).toEqual(before?.rows);
    expect(after?.ready).toBe(false);
    expect(JSON.stringify(after)).not.toContain('Suy nghĩ tạm');
    expect(apply).toHaveBeenCalledOnce();
    const progress = events.filter((e) => e.type === 'assistant.progress');
    expect(progress.map((e) => e.event)).toEqual(kind === 'blocked' ? [
      { type: 'thinking', delta: 'Suy nghĩ tạm' }, { type: 'blocked', message: refusal },
    ] : []);
    expect(events.at(-1)).toMatchObject({ type: 'assistant.done', scope: 'import', importId: id });
    expect(others).toEqual([]);
    await app.close();
  });
});

describe('C6 [1] phiên AI nhiều file', () => {
  it('trả bản gốc trước extract, chỉ chủ nhận tiến trình, AI và /source dùng cùng bảng gộp', async () => {
    const pause = gate();
    const ai = vi.fn(fakePython.assistantMaterialImport);
    const { app, id, get, upload, files, path, url, events, others, done } = await setup({
      materialImportExtract: async ({ filename }) => {
        await pause.wait;
        return filename.endsWith('.pdf') ? { ...doc, kind: 'pdf', truncated: true } : {
          ...doc, sheets: [{ ...doc.sheets[0], row_numbers: [3] }],
        };
      },
      assistantMaterialImport: ai,
    });
    expect((await get(path)).json()).toMatchObject({ mode: 'ai', status: 'open', messages: [], hasSource: false });
    expect((await get(url)).json()).toEqual({ items: [] });
    expect((await get(path + '/source')).statusCode).toBe(404);
    const res = await upload(['a.xlsx', 'b.pdf']);
    expect(res.statusCode).toBe(201);
    const [a, b] = res.json().items;
    expect(a).toMatchObject({ position: 0, name: 'a.xlsx', status: 'uploaded', storage_url: expect.stringMatching(/^fake:/), thumbnail_url: null });
    expect(b).toMatchObject({ position: 1, name: 'b.pdf', status: 'uploaded', thumbnail_url: expect.stringContaining('thumb.jpg') });
    expect([...files.resourceTypes.values()]).toEqual(['raw', 'image']);
    expect([...files.files.values()][0]).toEqual(Buffer.from('data'));
    expect(ai).not.toHaveBeenCalled();
    await vi.waitFor(() => expect(events).toContainEqual(expect.objectContaining({
      type: 'import.file', scope: 'import', importId: id, file: expect.objectContaining({ id: a.id, status: 'extracting' }),
    })));
    const reading = (await get(url + '/' + a.id)).json();
    expect(reading).toMatchObject({ status: 'extracting', document: null });
    expect(reading.storage_url).not.toBe(a.storage_url);
    expect((await app.inject({ method: 'POST', url: path + '/commit', headers: THO })).statusCode).toBe(409);
    pause.release();
    await vi.waitFor(() => expect(done()).toBe(1));
    const source = (await get(path + '/source')).json();
    expect(source).toMatchObject({ kind: 'merged', truncated: true, sheets: [{ name: '[1] BG' }, { name: '[2] BG' }] });
    expect(ai).toHaveBeenCalledExactlyOnceWith(expect.objectContaining({ event: 'start', document: {
      ...source, filename: 'a.xlsx, b.pdf', sheets: [
        { name: '[1] BG', rows: doc.sheets[0]!.rows, file_id: a.id, file_name: a.name, table_index: 0, row_numbers: [3] },
        { ...source.sheets[1], file_id: b.id, file_name: b.name, table_index: 0 },
      ],
    } }));
    expect((await get(path)).json().messages).toHaveLength(1);
    expect((await get(url + '/' + a.id)).json().document.sheets[0]).toEqual({ ...doc.sheets[0], rowNumbers: [3] });
    expect((await get(url)).json().items[0]).not.toHaveProperty('document');
    for (const file of [a, b]) {
      expect(events.flatMap((e) => e.type === 'import.file' && e.file.id === file.id ? [e.file.status] : []))
        .toEqual(['uploaded', 'extracting', 'ready']);
    }
    expect(events).toContainEqual(expect.objectContaining({ type: 'assistant.progress', scope: 'import', importId: id }));
    expect(others).toEqual([]);
    await app.close();
  });

  it('chặn khách, thợ khác, sai phiên và thay đổi sau khi nhập', async () => {
    const { app, id, store, get, upload, remove, files, url, done } = await setup();
    expect((await app.inject({ method: 'POST', url: base, headers: KHACH })).statusCode).toBe(403);
    expect((await upload(['a.csv'], other)).statusCode).toBe(404);
    expect(files.files.size).toBe(0);
    const [f] = (await upload(['a.csv'])).json().items;
    await vi.waitFor(() => expect(done()).toBe(1));
    expect((await get(url, other)).statusCode).toBe(404);
    expect((await get(url + '/' + f.id, other)).statusCode).toBe(404);
    expect((await remove(f.id, other)).statusCode).toBe(404);
    const another = (await app.inject({ method: 'POST', url: base, headers: THO, payload: {} })).json().id;
    expect((await get(`${base}/${another}/files/${f.id}`)).statusCode).toBe(404);
    await store.materialImports.update(id, { status: 'committed' });
    expect((await remove(f.id)).statusCode).toBe(409);
    expect((await upload(['b.csv'])).statusCode).toBe(409);
    expect(files.files.size).toBe(1);
    await app.close();
  });

  it('lỗi đọc riêng từng file ảnh, giữ bản gốc và vẫn chạy AI với bảng đọc được', async () => {
    const ai = vi.fn(fakePython.assistantMaterialImport);
    const { app, get, upload, path, url, events, done } = await setup({
      assistantMaterialImport: ai,
      materialImportExtract: async ({ filename }) => {
        if (filename.endsWith('.csv')) return doc;
        throw new AppError('VALIDATION_ERROR', 'Estimator không đọc ảnh');
      },
      // C6 [5b]: ảnh do assistant đọc; ở đây giả assistant từ chối từng ảnh.
      assistantReadImageTable: async () => { throw new AppError('VALIDATION_ERROR', 'Chưa đọc được ảnh'); },
    });
    const res = await upload(['a.png', 'b.jpg', 'c.heic', 'd.csv']);
    expect(res.statusCode).toBe(201);
    await vi.waitFor(() => expect(done()).toBe(1));
    const list = (await get(url)).json().items;
    expect(ai.mock.calls[0]![0]).toMatchObject({ new_files: [{ file_id: list[3].id, file_name: 'd.csv' }] });
    for (const f of list.slice(0, 3)) {
      expect(f).toMatchObject({ status: 'failed', error: 'Chưa đọc được ảnh', thumbnail_url: expect.any(String) });
    }
    expect(events.filter((e) => e.type === 'import.file' && e.file.status === 'failed')).toHaveLength(3);
    expect((await get(path + '/source')).json()).toEqual(doc);
    await app.close();
  });

  it('xoá file trong lúc đọc và trong lượt AI không khôi phục lại dữ liệu cũ', async () => {
    const read = gate();
    const turn = gate();
    const ai = vi.fn(async () => { await turn.wait; return fakePython.assistantMaterialImport({}); });
    const { app, upload, remove, files, get, path, url, events } = await setup({
      materialImportExtract: async () => { await read.wait; return doc; },
      assistantMaterialImport: ai,
    });
    const destroy = vi.spyOn(files, 'delete');
    const [a, b] = (await upload(['a.csv', 'b.pdf'])).json().items;
    await vi.waitFor(() => expect(events.some((e) => e.type === 'import.file' && e.file.status === 'extracting')).toBe(true));
    expect((await remove(a.id)).statusCode).toBe(204);
    expect(destroy).toHaveBeenCalledWith(expect.any(String), 'raw');
    read.release();
    await vi.waitFor(() => expect(ai).toHaveBeenCalledOnce());
    expect((await get(path + '/source')).json()).toEqual(doc);
    expect((await remove(b.id)).statusCode).toBe(204);
    expect((await remove(b.id)).statusCode).toBe(404);
    expect(files.files.size).toBe(0);
    turn.release();
    await vi.waitFor(() => expect(events.some((e) => e.type === 'assistant.done')).toBe(true));
    expect((await get(path + '/source')).statusCode).toBe(404);
    expect((await get(url)).json()).toEqual({ items: [] });
    expect((await get(path)).json()).toMatchObject({ messages: [], rows: [], hasSource: false });
    await app.close();
  });

  it('kiểm loại, kích thước, file rỗng và dọn đợt tải dở khi Cloudinary lỗi', async () => {
    const { app, files, upload, get, url } = await setup({}, { MATERIAL_IMPORT_MAX_BYTES: '8' });
    expect((await upload([])).statusCode).toBe(400);
    expect((await upload(['a.csv'], THO, '')).statusCode).toBe(400);
    expect((await upload(['a.xlsx', 'x.exe'])).statusCode).toBe(400);
    expect((await upload(['a.csv'], THO, '123456789')).statusCode).toBe(413);
    const save = files.upload;
    vi.spyOn(files, 'upload').mockImplementationOnce(save).mockRejectedValueOnce(new AppError('UPSTREAM_ERROR', 'Upload lỗi'));
    expect((await upload(['a.csv', 'b.pdf'])).statusCode).toBe(502);
    expect(files.files.size).toBe(0);
    expect((await get(url)).json()).toEqual({ items: [] });
    await app.close();
  });

  it('hai đợt tải chồng nhau chỉ chạy một lượt trên cả hai file, nhập đúng các dòng đã kiểm', async () => {
    const pause = gate();
    const ai = vi.fn(async () => ({
      message: 'Đã ghép hai bảng', questions: [], patches: [], excluded: [], dropped: [],
      prompt_version: 'material-import/test', model: 'fake', ready: true,
      mappings: ['[1] BG', '[2] BG'].map((sheet) => ({
        sheet, first_row: 1, columns: { name: 0, unit_price: 1 }, category_id: 'gach-lat-nen',
      })),
    }));
    const { app, upload, get, path, url, done } = await setup({
      materialImportExtract: async ({ filename }) => {
        await pause.wait;
        return { ...doc, sheets: [{ name: 'BG', rows: [[filename, '12500']] }] };
      },
      assistantMaterialImport: ai,
    });
    const responses = await Promise.all([upload(['a.xlsx']), upload(['b.xlsx'])]);
    expect(responses.map((r) => r.statusCode)).toEqual([201, 201]);
    const list = (await get(url)).json().items;
    expect(list).toMatchObject([{ position: 0 }, { position: 1 }]);
    pause.release();
    await vi.waitFor(() => expect(done()).toBe(1));
    expect(ai).toHaveBeenCalledOnce();
    expect(ai).toHaveBeenCalledWith(expect.objectContaining({
      new_files: list.map((f: { id: string; name: string }) => ({ file_id: f.id, file_name: f.name })),
    }));
    expect((await get(path)).json()).toMatchObject({
      ready: true, rows: [{ ref: '[1] BG!R1', name: list[0].name }, { ref: '[2] BG!R1', name: list[1].name }],
    });
    const result = await app.inject({ method: 'POST', url: path + '/commit', headers: THO, payload: { skipRefs: ['[1] BG!R1'] } });
    expect(result.json()).toMatchObject({ created: 1, skipped: 1 });
    await app.close();
  });

  it('lỗi AI có thông báo trên phiên, bảng đã đọc vẫn xem được', async () => {
    const { app, upload, get, path } = await setup({ assistantMaterialImport: async () => { throw new Error('offline'); } });
    await upload(['a.csv']);
    await vi.waitFor(async () => expect((await get(path)).json().errors).toHaveLength(1));
    expect((await get(path + '/source')).json()).toEqual(doc);
    await app.close();
  });
});

describe('C6 [1] chuyển dữ liệu cũ', () => {
  it('JSON cũ chỉ sinh một file dù mở lại store', async () => {
    const dir = mkdtempSync(join(tmpdir(), 'handoff-c6-'));
    try {
      const path = join(dir, 'db.json');
      const id = randomUUID();
      writeFileSync(path, JSON.stringify({ materialImports: [{ ...legacy, id, createdAt: new Date().toISOString() }] }));
      const first = await createMemoryStore(path).materialImportFiles.listByImport(id);
      expect(first).toMatchObject([{ name: 'cu.xlsx', status: 'ready', document: doc }]);
      expect(await createMemoryStore(path).materialImportFiles.listByImport(id)).toEqual(first);
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });

  it.runIf(process.env.TEST_STORE === 'postgres')('0030 sao chép document thật, bỏ qua phiên không có bảng', async () => {
    const schema = 't_c6_' + randomUUID().replaceAll('-', '');
    const store = await createPgStore((process.env.TEST_DATABASE_URL || process.env.DATABASE_URL)!, schema);
    try {
      const db = store.db.withSchema(schema);
      await db.schema.dropTable('material_import_files').execute();
      await db.deleteFrom('_migrations').where('name', '=', '0030_material_import_files').execute();
      const old = await store.materialImports.create(legacy);
      const empty = await store.materialImports.create({ ...legacy, document: null });
      expect(await migrate(store.db, schema)).toEqual(['0030_material_import_files']);
      expect(await migrate(store.db, schema)).toEqual([]);
      const rows = await store.materialImportFiles.listByImport(old.id);
      expect(rows).toMatchObject([{ name: 'cu.xlsx', status: 'ready', position: 0, document: doc, createdAt: old.createdAt }]);
      expect(rows[0]?.storageUrl).toBeUndefined();
      expect(await store.materialImportFiles.listByImport(empty.id)).toEqual([]);
    } finally {
      await dropSchema(store.db, schema);
      await store.close();
    }
  });
});

describe('C6 [5b] ảnh chụp bảng giá', () => {
  it('ảnh do assistant đọc (không qua estimator), lưu bảng nháp + ô không chắc; file khác vẫn qua estimator', async () => {
    const extract = vi.fn(async () => doc);
    const read = vi.fn(fakePython.assistantReadImageTable);
    const { app, upload, get, url, done } = await setup({ materialImportExtract: extract, assistantReadImageTable: read });
    const r = await upload(['chup.jpg', 'bg.xlsx']);
    expect(r.statusCode).toBe(201);
    const [img, xlsx] = r.json().items;
    expect(img.thumbnail_url).toBeTruthy();
    await vi.waitFor(() => expect(done()).toBeGreaterThanOrEqual(1));
    expect(read).toHaveBeenCalledTimes(1);
    expect(read.mock.calls[0]![0]).toMatchObject({ filename: 'chup.jpg', mime: 'image/jpeg' });
    expect(extract).toHaveBeenCalledTimes(1);
    const detail = (await get(`${url}/${img.id}`)).json();
    expect(detail).toMatchObject({ status: 'ready', document: { kind: 'image', sheets: [{ name: 'Ảnh', rowNumbers: [1, 2], uncertain: [[1, 1]] }] } });
    expect((await get(`${url}/${xlsx.id}`)).json().status).toBe('ready');
    await app.close();
  });

  it('assistant không đọc được ảnh → file lỗi, không chặn file khác', async () => {
    const { app, upload, get, url, done } = await setup({
      assistantReadImageTable: async () => { throw new AppError('UPSTREAM_ERROR', 'quá tải'); },
    });
    const [img, xlsx] = (await upload(['chup.png', 'bg.xlsx'])).json().items;
    await vi.waitFor(() => expect(done()).toBeGreaterThanOrEqual(1));
    expect((await get(`${url}/${img.id}`)).json()).toMatchObject({ status: 'failed', error: 'Không đọc được file' });
    expect((await get(`${url}/${xlsx.id}`)).json().status).toBe('ready');
    await app.close();
  });
});

describe('C6 [7] phiên nhập dở', () => {
  it('liệt kê đang dở / đã nhập của riêng thợ, xoá phiên dở (dọn Cloudinary), không xoá phiên đã nhập', async () => {
    const { app, store, files, id, upload, done, get } = await setup();
    await upload(['bg.xlsx']);
    await vi.waitFor(() => expect(done()).toBeGreaterThanOrEqual(1));
    const second = (await app.inject({ method: 'POST', url: base, headers: THO })).json().id as string;
    const committed = await store.materialImports.create({ ...legacy, document: null, status: 'committed', committedAt: '2026-12-22T00:00:00Z' });

    // Phiên rỗng được dùng lại và không hiện trong danh sách phiên dở.
    expect((await app.inject({ method: 'POST', url: base, headers: THO })).json().id).toBe(second);
    const open = (await get(`${base}?status=open`)).json().items as { id: string; fileNames: string[] }[];
    expect(open.map((x) => x.id)).toEqual([id]);
    expect(open.find((x) => x.id === id)!.fileNames).toEqual(['bg.xlsx']);
    expect((await get(`${base}?status=done`)).json().items.map((x: { id: string }) => x.id)).toEqual([committed.id]);
    expect((await get(`${base}?status=open`, other)).json().items).toEqual([]);
    expect((await get(`${base}?status=xx`)).statusCode).toBe(400);

    const destroy = vi.spyOn(files, 'delete');
    expect((await app.inject({ method: 'DELETE', url: `${base}/${id}`, headers: other })).statusCode).toBe(404);
    expect((await app.inject({ method: 'DELETE', url: `${base}/${id}`, headers: THO })).statusCode).toBe(204);
    expect(destroy).toHaveBeenCalledTimes(1);
    expect(await store.materialImports.get(id)).toBeUndefined();
    expect(await store.materialImportFiles.listByImport(id)).toEqual([]);
    expect((await get(`${base}/${id}`)).statusCode).toBe(404);
    expect((await app.inject({ method: 'DELETE', url: `${base}/${committed.id}`, headers: THO })).statusCode).toBe(409);
    await app.close();
  });
});
