import { randomUUID } from 'node:crypto';
import { describe, expect, it } from 'vitest';
import { createFakeStorage } from '../src/storage/file-storage.js';
import { buildApp } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import { KHACH, NGUOI_LA, THO, fakeJpeg, fakePython, fakeVerifier, setupProject, testStore } from './helpers.js';

/** multipart có tên file tuỳ ý (helpers.multipart luôn đặt anhN.jpg). */
function upload(fields: Record<string, string>, files: { name: string; data: Buffer }[]) {
  const boundary = `----chat${randomUUID()}`;
  const parts: Buffer[] = [];
  for (const [k, v] of Object.entries(fields)) parts.push(Buffer.from(`--${boundary}\r\nContent-Disposition: form-data; name="${k}"\r\n\r\n${v}\r\n`));
  for (const f of files) {
    parts.push(Buffer.from(`--${boundary}\r\nContent-Disposition: form-data; name="file"; filename="${f.name}"\r\nContent-Type: application/octet-stream\r\n\r\n`));
    parts.push(f.data, Buffer.from('\r\n'));
  }
  parts.push(Buffer.from(`--${boundary}--\r\n`));
  return { payload: Buffer.concat(parts), headers: { 'content-type': `multipart/form-data; boundary=${boundary}` } };
}

const pdf = (tag = 'a') => Buffer.from(`%PDF-1.7 ${tag}`);
const m4a = (tag = 'a') => Buffer.concat([Buffer.from([0, 0, 0, 0x20]), Buffer.from(`ftypM4A ${tag}`)]);

async function setup() {
  const files = createFakeStorage();
  const app = await buildApp({ config: loadConfig({}), verifier: fakeVerifier, python: fakePython, store: await testStore(), files });
  const { client } = await setupProject(app as never);
  const conv = (await app.inject({ method: 'POST', url: `/v1/chats/by-client/${client.id}`, headers: THO })).json();
  const post = (headers: Record<string, string>, fields: Record<string, string>, list: { name: string; data: Buffer }[]) => {
    const m = upload(fields, list);
    return app.inject({ method: 'POST', url: `/v1/chats/${conv.id}/attachments`, headers: { ...headers, ...m.headers }, payload: m.payload });
  };
  const send = (headers: Record<string, string>, body: object) =>
    app.inject({ method: 'POST', url: `/v1/chats/${conv.id}/messages`, headers, payload: body });
  return { app, files, conv, post, send };
}

/** E7b [1]: ghi âm, tệp, trả lời trích dẫn. */
describe('chats: ghi âm, tệp, trả lời', () => {
  it('ghi âm hợp lệ: Cloudinary video, thời lượng, gửi riêng; preview "[Ghi âm]"', async () => {
    const { app, files, post, send } = await setup();
    const r = await post(KHACH, { kind: 'audio', durationMs: '42000' }, [{ name: 'voice.m4a', data: m4a() }]);
    expect(r.statusCode).toBe(201);
    const a = r.json().items[0];
    expect(a).toMatchObject({ kind: 'audio', format: 'm4a', durationMs: 42000 });
    expect(a.thumbUrl).toBeUndefined();
    expect([...files.resourceTypes.values()]).toEqual(['video']);

    expect((await send(KHACH, { clientMsgId: 'v0', text: 'kèm chữ', attachmentIds: [a.id] })).statusCode).toBe(400);
    expect((await send(KHACH, { clientMsgId: 'v1', attachmentIds: [a.id] })).statusCode).toBe(201);
    const list = (await app.inject({ url: '/v1/chats', headers: THO })).json().items;
    expect(list[0].lastMessage.preview).toBe('[Ghi âm]');
    const url = await app.inject({ url: `/v1/chat-attachments/${a.id}/url`, headers: THO });
    expect(url.json().url).toMatch(/^fake:\/\/handoff\/chats\/.+\/audio\//);
  });

  it('ghi âm > 3 phút bị xoá khỏi kho + 400; sai loại / 2 file → 400', async () => {
    const { files, post } = await setup();
    const long = await post(KHACH, { kind: 'audio', durationMs: '200000' }, [{ name: 'dai.m4a', data: m4a('dai') }]);
    expect(long.statusCode).toBe(400);
    expect(files.files.size).toBe(0);
    expect((await post(KHACH, { kind: 'audio' }, [{ name: 'x.exe', data: m4a() }])).statusCode).toBe(400);
    expect((await post(KHACH, { kind: 'audio' }, [{ name: 'gia.m4a', data: Buffer.from('không phải âm thanh') }])).statusCode).toBe(400);
    expect((await post(KHACH, { kind: 'audio' }, [{ name: 'a.m4a', data: m4a('1') }, { name: 'b.m4a', data: m4a('2') }])).statusCode).toBe(400);
  });

  it('tệp: pdf hợp lệ (raw, đuôi trong publicId, giữ tên), .exe / pdf giả → 400; preview "[Tệp] tên"', async () => {
    const { app, files, post, send } = await setup();
    const r = await post(THO, { kind: 'file' }, [{ name: '../../Bao gia\u0007 T12.pdf', data: pdf() }]);
    expect(r.statusCode).toBe(201);
    const a = r.json().items[0];
    expect(a).toMatchObject({ kind: 'file', format: 'pdf', fileName: 'Bao gia T12.pdf' });
    const [publicId] = [...files.files.keys()];
    expect(publicId).toMatch(/\/file\/[0-9a-f]{64}\.pdf$/);
    expect(files.resourceTypes.get(publicId!)).toBe('raw');

    expect((await post(THO, { kind: 'file' }, [{ name: 'virus.exe', data: pdf() }])).statusCode).toBe(400);
    expect((await post(THO, { kind: 'file' }, [{ name: 'gia.pdf', data: Buffer.from('PK\u0003\u0004 không phải pdf') }])).statusCode).toBe(400);
    const xlsx = Buffer.concat([Buffer.from([0x50, 0x4b, 0x03, 0x04]), Buffer.from('x')]);
    expect((await post(THO, { kind: 'file' }, [{ name: 'du-toan.xlsx', data: xlsx }])).statusCode).toBe(201);
    const six = Array.from({ length: 6 }, (_, i) => ({ name: `f${i}.pdf`, data: pdf(String(i)) }));
    expect((await post(THO, { kind: 'file' }, six)).statusCode).toBe(400);
    expect((await post(NGUOI_LA, { kind: 'file' }, [{ name: 'a.pdf', data: pdf() }])).statusCode).toBe(404);

    expect((await send(THO, { clientMsgId: 'f1', text: 'Báo giá đây anh', attachmentIds: [a.id] })).statusCode).toBe(201);
    expect((await send(THO, { clientMsgId: 'f2', attachmentIds: [a.id] })).statusCode).toBe(400);
    const list = (await app.inject({ url: '/v1/chats', headers: KHACH })).json().items;
    expect(list[0].lastMessage.preview).toBe('Báo giá đây anh');
  });

  it('trả lời: cùng cuộc được (có replyTo kể cả ngoài trang), khác cuộc → 400', async () => {
    const { app, post, send } = await setup();
    const img = (await post(KHACH, {}, [{ name: 'a.jpg', data: fakeJpeg('r') }])).json().items[0];
    const orig = (await send(KHACH, { clientMsgId: 'o1', attachmentIds: [img.id] })).json();
    for (let i = 0; i < 3; i++) await send(KHACH, { clientMsgId: `x${i}`, text: `tin ${i}` });
    const reply = await send(THO, { clientMsgId: 'r1', text: 'Ảnh này rõ rồi', replyToId: orig.id });
    expect(reply.statusCode).toBe(201);
    expect(reply.json().replyTo).toMatchObject({ id: orig.id, senderUid: 'kh1', preview: '[Ảnh]', attachmentKind: 'image' });
    expect(reply.json().replyTo.thumbUrl).toMatch(/^fake:\/\//);
    const page = (await app.inject({ url: `/v1/chats/${orig.conversationId}/messages?limit=1`, headers: KHACH })).json();
    expect(page.items[0].replyTo.id).toBe(orig.id);

    // Cuộc khác (thợ khác, khách khác).
    const other = await setup();
    const foreign = (await other.send(KHACH, { clientMsgId: 'z', text: 'cuộc khác' })).json();
    expect((await send(THO, { clientMsgId: 'r2', text: 'x', replyToId: foreign.id })).statusCode).toBe(400);
    expect((await send(THO, { clientMsgId: 'r3', text: 'x', replyToId: randomUUID() })).statusCode).toBe(400);
  });

  it('ảnh vẫn chạy như E7a (kind mặc định image)', async () => {
    const { post } = await setup();
    expect((await post(KHACH, {}, [{ name: 'a.jpg', data: fakeJpeg('q') }])).json().items[0]).toMatchObject({ kind: 'image', format: 'jpg' });
  });
});
