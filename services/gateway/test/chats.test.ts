import { describe, expect, it } from 'vitest';
import { KHACH, NGUOI_LA, THO, fakeJpeg, multipart, setupProject, testApp } from './helpers.js';

type App = Awaited<ReturnType<typeof testApp>>;

const THO2 = { 'x-dev-user': 'tho2:contractor' };

/** Thợ có khách (đã nhận lời mời) + cuộc chat. */
async function setup(app: App, opts: { accept?: boolean } = {}) {
  const { project, client } = await setupProject(app, opts);
  const conv = (await app.inject({ method: 'POST', url: `/v1/chats/by-client/${client.id}`, headers: THO })).json();
  return { project, client, conv };
}

const send = (app: App, headers: Record<string, string>, convId: string, body: object) =>
  app.inject({ method: 'POST', url: `/v1/chats/${convId}/messages`, headers, payload: body });

async function upload(app: App, headers: Record<string, string>, convId: string, tags: string[]) {
  const m = multipart({}, tags.map(fakeJpeg));
  return app.inject({ method: 'POST', url: `/v1/chats/${convId}/attachments`, headers: { ...headers, ...m.headers }, payload: m.payload });
}

/** E7 [3]: API nhắn tin thợ ↔ khách. */
describe('chats API', () => {
  it('thợ mở cuộc theo khách của mình (cùng id), khách của thợ khác → 404', async () => {
    const app = await testApp();
    const { client, conv } = await setup(app);
    expect(conv).toMatchObject({ clientId: client.id, contractorId: 'tho1', peer: { name: 'Anh An', hasAccount: true }, lastMessage: null, unread: 0 });
    expect(conv.projects).toEqual([{ id: expect.any(String), name: 'Nhà anh An' }]);
    const again = await app.inject({ method: 'POST', url: `/v1/chats/by-client/${client.id}`, headers: THO });
    expect(again.json().id).toBe(conv.id);
    expect((await app.inject({ method: 'POST', url: `/v1/chats/by-client/${client.id}`, headers: THO2 })).statusCode).toBe(404);
    expect((await app.inject({ method: 'POST', url: `/v1/chats/by-client/${client.id}`, headers: KHACH })).statusCode).toBe(403);
    expect((await app.inject({ url: `/v1/chats/${conv.id}`, headers: THO2 })).statusCode).toBe(404);
  });

  it('khách chưa nhận lời mời không thấy cuộc; nhận rồi thấy cả khi chưa có tin', async () => {
    const app = await testApp();
    const { conv } = await setup(app, { accept: false });
    expect(conv.peer.hasAccount).toBe(false);
    expect((await app.inject({ url: '/v1/chats', headers: KHACH })).json().items).toEqual([]);
    expect((await app.inject({ url: `/v1/chats/${conv.id}`, headers: KHACH })).statusCode).toBe(404);

    const invites = (await app.inject({ url: '/v1/invites/mine', headers: KHACH })).json().items;
    await app.inject({ method: 'POST', url: `/v1/invites/${invites[0].id}/accept`, headers: KHACH });
    const items = (await app.inject({ url: '/v1/chats', headers: KHACH })).json().items;
    expect(items).toHaveLength(1);
    expect(items[0]).toMatchObject({ id: conv.id, peer: { hasAccount: true }, projects: [{ name: 'Nhà anh An' }], lastMessage: null });
    // Thợ: danh sách chỉ gồm cuộc đã có tin.
    expect((await app.inject({ url: '/v1/chats', headers: THO })).json().items).toEqual([]);
  });

  it('by-project: thợ và khách đã nhận được, người lạ / khách chưa nhận → 404', async () => {
    const app = await testApp();
    const { project, conv } = await setup(app);
    const asClient = await app.inject({ method: 'POST', url: `/v1/chats/by-project/${project.id}`, headers: KHACH });
    expect(asClient.json()).toMatchObject({ id: conv.id, peer: { name: 'Thợ' } });
    expect((await app.inject({ method: 'POST', url: `/v1/chats/by-project/${project.id}`, headers: THO })).json().id).toBe(conv.id);
    expect((await app.inject({ method: 'POST', url: `/v1/chats/by-project/${project.id}`, headers: NGUOI_LA })).statusCode).toBe(404);

    const app2 = await testApp();
    const pending = await setup(app2, { accept: false });
    expect((await app2.inject({ method: 'POST', url: `/v1/chats/by-project/${pending.project.id}`, headers: KHACH })).statusCode).toBe(404);
  });

  it('gửi tin: kiểm dữ liệu, chống gửi trùng, không cho người lạ', async () => {
    const app = await testApp();
    const { conv } = await setup(app);
    expect((await send(app, THO, conv.id, { clientMsgId: 'a1', text: '   ' })).statusCode).toBe(400);
    expect((await send(app, THO, conv.id, { clientMsgId: 'a1', text: 'x'.repeat(4001) })).statusCode).toBe(400);
    expect((await send(app, THO, conv.id, { clientMsgId: 'có dấu', text: 'hi' })).statusCode).toBe(400);
    expect((await send(app, NGUOI_LA, conv.id, { clientMsgId: 'a1', text: 'hi' })).statusCode).toBe(404);

    const first = await send(app, THO, conv.id, { clientMsgId: 'a1', text: '  Chào anh  ' });
    expect(first.statusCode).toBe(201);
    expect(first.json()).toMatchObject({ text: 'Chào anh', senderUid: 'tho1', senderRole: 'contractor', attachments: [] });
    const again = await send(app, THO, conv.id, { clientMsgId: 'a1', text: 'Chào anh' });
    expect(again.statusCode).toBe(200);
    expect(again.json().id).toBe(first.json().id);
    // Cùng clientMsgId nhưng người gửi khác là tin khác.
    expect((await send(app, KHACH, conv.id, { clientMsgId: 'a1', text: 'Dạ' })).statusCode).toBe(201);
    const page = (await app.inject({ url: `/v1/chats/${conv.id}/messages`, headers: KHACH })).json();
    expect(page.items.map((m: { text: string }) => m.text)).toEqual(['Chào anh', 'Dạ']);
  });

  it('ảnh: tải trước rồi gửi kèm; tệp của người khác / đã gửi / quá 10 → 400; preview "[2 ảnh]"', async () => {
    const app = await testApp();
    const { conv } = await setup(app);
    const up = await upload(app, KHACH, conv.id, ['a', 'b']);
    expect(up.statusCode).toBe(201);
    const ids = up.json().items.map((a: { id: string }) => a.id);
    expect(up.json().items[0]).toMatchObject({ kind: 'image', format: 'jpg' });
    expect(up.json().items[0].thumbUrl).toMatch(/^fake:\/\/handoff\/chats\//);
    expect(up.json().items[0].publicId).toBeUndefined();

    // Chưa gửi: người kia không xem được URL gốc.
    expect((await app.inject({ url: `/v1/chat-attachments/${ids[0]}/url`, headers: THO })).statusCode).toBe(404);
    expect((await send(app, THO, conv.id, { clientMsgId: 't1', attachmentIds: [ids[0]] })).statusCode).toBe(400);

    const sent = await send(app, KHACH, conv.id, { clientMsgId: 'k1', attachmentIds: ids });
    expect(sent.statusCode).toBe(201);
    expect(sent.json().attachments).toHaveLength(2);
    expect((await send(app, KHACH, conv.id, { clientMsgId: 'k2', attachmentIds: [ids[0]] })).statusCode).toBe(400);
    const url = await app.inject({ url: `/v1/chat-attachments/${ids[0]}/url`, headers: THO });
    expect(url.json().url).toMatch(/^fake:\/\//);
    expect((await app.inject({ url: `/v1/chat-attachments/${ids[0]}/url`, headers: NGUOI_LA })).statusCode).toBe(404);

    const eleven = Array.from({ length: 11 }, () => ids[0]);
    expect((await send(app, KHACH, conv.id, { clientMsgId: 'k3', attachmentIds: eleven })).statusCode).toBe(400);
    const notImage = multipart({}, [Buffer.from('hello')]);
    expect((await app.inject({ method: 'POST', url: `/v1/chats/${conv.id}/attachments`, headers: { ...KHACH, ...notImage.headers }, payload: notImage.payload })).statusCode).toBe(400);
    expect((await upload(app, NGUOI_LA, conv.id, ['z'])).statusCode).toBe(404);

    const list = (await app.inject({ url: '/v1/chats', headers: THO })).json().items;
    expect(list[0].lastMessage).toMatchObject({ preview: '[2 ảnh]', senderUid: 'kh1' });
  });

  it('phân trang before / after, hasMore', async () => {
    const app = await testApp();
    const { conv } = await setup(app);
    for (let i = 1; i <= 5; i++) await send(app, THO, conv.id, { clientMsgId: `m${i}`, text: `tin ${i}` });
    const texts = (r: { json(): { items: { text: string }[] } }) => r.json().items.map((m) => m.text);
    const last2 = await app.inject({ url: `/v1/chats/${conv.id}/messages?limit=2`, headers: KHACH });
    expect(texts(last2)).toEqual(['tin 4', 'tin 5']);
    expect(last2.json().hasMore).toBe(true);
    const older = await app.inject({ url: `/v1/chats/${conv.id}/messages?limit=2&before=${last2.json().items[0].seq}`, headers: KHACH });
    expect(texts(older)).toEqual(['tin 2', 'tin 3']);
    const oldest = await app.inject({ url: `/v1/chats/${conv.id}/messages?limit=2&before=${older.json().items[0].seq}`, headers: KHACH });
    expect(texts(oldest)).toEqual(['tin 1']);
    expect(oldest.json().hasMore).toBe(false);
    const after = await app.inject({ url: `/v1/chats/${conv.id}/messages?limit=3&after=${oldest.json().items[0].seq}`, headers: KHACH });
    expect(texts(after)).toEqual(['tin 2', 'tin 3', 'tin 4']);
    expect(after.json().hasMore).toBe(true);
    expect((await app.inject({ url: `/v1/chats/${conv.id}/messages?before=1&after=1`, headers: KHACH })).statusCode).toBe(400);
    expect((await app.inject({ url: `/v1/chats/${conv.id}/messages?limit=51`, headers: KHACH })).statusCode).toBe(400);
  });

  it('chưa đọc + đánh dấu đã đọc: không lùi, không vượt tin cuối; người gửi tự đọc tin mình', async () => {
    const app = await testApp();
    const { conv } = await setup(app);
    const a = (await send(app, THO, conv.id, { clientMsgId: 'a', text: '1' })).json();
    const b = (await send(app, THO, conv.id, { clientMsgId: 'b', text: '2' })).json();
    expect((await app.inject({ url: '/v1/chats/unread-count', headers: KHACH })).json()).toEqual({ total: 2 });
    expect((await app.inject({ url: '/v1/chats/unread-count', headers: THO })).json()).toEqual({ total: 0 });

    const r1 = await app.inject({ method: 'POST', url: `/v1/chats/${conv.id}/read`, headers: KHACH, payload: { seq: a.seq } });
    expect(r1.json()).toEqual({ lastReadSeq: a.seq });
    expect((await app.inject({ url: '/v1/chats/unread-count', headers: KHACH })).json()).toEqual({ total: 1 });
    const back = await app.inject({ method: 'POST', url: `/v1/chats/${conv.id}/read`, headers: KHACH, payload: { seq: 0 } });
    expect(back.json()).toEqual({ lastReadSeq: a.seq });
    const over = await app.inject({ method: 'POST', url: `/v1/chats/${conv.id}/read`, headers: KHACH, payload: { seq: b.seq + 100 } });
    expect(over.json()).toEqual({ lastReadSeq: b.seq });

    const fromTho = (await app.inject({ url: `/v1/chats/${conv.id}`, headers: THO })).json();
    expect(fromTho).toMatchObject({ peerLastReadSeq: b.seq, myLastReadSeq: b.seq, unread: 0, lastMessage: { preview: '2' } });
  });
});
