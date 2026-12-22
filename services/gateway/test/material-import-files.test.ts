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
  return { app, store, files, id, path, url, get, remove, upload, events, others, done };
}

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
    const { app, get, upload, path, url, events, done } = await setup({
      materialImportExtract: async ({ filename }) => {
        if (filename.endsWith('.csv')) return doc;
        throw new AppError('VALIDATION_ERROR', 'Chưa đọc được ảnh');
      },
    });
    const res = await upload(['a.png', 'b.jpg', 'c.heic', 'd.csv']);
    expect(res.statusCode).toBe(201);
    await vi.waitFor(() => expect(done()).toBe(1));
    const list = (await get(url)).json().items;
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
