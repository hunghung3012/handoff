import { describe, expect, it } from 'vitest';
import { createWsTickets } from '../src/realtime/ws-tickets.js';
import { KHACH, NGUOI_LA, THO, post, setupContract, setupProject, testApp } from './helpers.js';

type App = Awaited<ReturnType<typeof testApp>>;
type WebSocket = Awaited<ReturnType<App['injectWS']>>;

/** Mở socket bằng vé mới của người gọi; gom sự kiện nhận được. */
async function connect(app: App, headers: Record<string, string>) {
  const { ticket } = (await app.inject({ method: 'POST', url: '/v1/chats/ws-ticket', headers })).json();
  const ws = await app.injectWS(`/v1/chats/ws?ticket=${ticket}`);
  const events: { type: string; [k: string]: unknown }[] = [];
  ws.on('message', (d: Buffer) => events.push(JSON.parse(d.toString())));
  return { ws, events, ticket: ticket as string };
}

/** Chờ tới khi có sự kiện thoả điều kiện (tối đa 1 s). */
async function waitFor<T>(fn: () => T | undefined, ms = 1000): Promise<T> {
  const end = Date.now() + ms;
  for (;;) {
    const v = fn();
    if (v) return v;
    if (Date.now() > end) throw new Error('hết giờ chờ sự kiện');
    await new Promise((r) => setTimeout(r, 10));
  }
}

const closed = (ws: WebSocket) => new Promise<number>((r) => ws.on('close', (code: number) => r(code)));

/** E7 [4]: vé + WebSocket + phát sự kiện. */
describe('chats WebSocket', () => {
  it('vé dùng 1 lần, hết hạn thì bỏ', () => {
    let t = 0;
    const tickets = createWsTickets({ ttlMs: 1000, now: () => t });
    const user = { uid: 'u', role: 'client' as const };
    const a = tickets.issue(user);
    expect(tickets.redeem(a)).toEqual(user);
    expect(tickets.redeem(a)).toBeUndefined();
    const b = tickets.issue(user);
    t = 1000;
    expect(tickets.redeem(b)).toBeUndefined();
    expect(tickets.redeem(undefined)).toBeUndefined();
  });

  it('xin vé cần đăng nhập; vé sai / dùng lại → đóng 4401', async () => {
    const app = await testApp();
    expect((await app.inject({ method: 'POST', url: '/v1/chats/ws-ticket' })).statusCode).toBe(401);
    const bad = await app.injectWS('/v1/chats/ws?ticket=khong-co');
    expect(await closed(bad)).toBe(4401);
    const ok = await connect(app, THO);
    const reuse = await app.injectWS(`/v1/chats/ws?ticket=${ok.ticket}`);
    expect(await closed(reuse)).toBe(4401);
    ok.ws.send(JSON.stringify({ type: 'ping' }));
    await waitFor(() => ok.events.find((e) => e.type === 'pong'));
    ok.ws.terminate();
    await app.close();
  });

  it('G4 [4]: hai bên nhận cùng một tin thanh toán như trong lịch sử, chưa đọc và không thể trả lời', async () => {
    const app = await testApp({ env: {
      VIETQR_BANK_BIN: '970422', VIETQR_ACCOUNT_NO: '0123456789', VIETQR_ACCOUNT_NAME: 'Nguyen Van Tho',
    } });
    const { project } = await setupContract(app);
    const draft = (await post(app, `/v1/projects/${project.id}/change-orders`, THO, {
      kind: 'manual', title: 'Vận chuyển', reason: 'Chuyển gạch', amountVnd: 2_000_000,
    })).json();
    const order = (await post(app, `/v1/change-orders/${draft.id}/export`, THO)).json();
    const { request } = (await app.inject({ url: `/v1/bank-transfers/${order.transferRequestId}`, headers: THO })).json();
    const tho = await connect(app, THO);
    const kh = await connect(app, KHACH);
    const other = await connect(app, NGUOI_LA);
    try {
      const simulate = () => post(app, '/v1/dev/bank-transfers/simulate', THO, {
        content: request.code, amountVnd: 1_500_000, providerTxId: 'chat-1',
      });
      const { tx } = (await simulate()).json();
      expect((await simulate()).json().duplicate).toBe(true);
      const { id } = (await post(app, `/v1/chats/by-project/${project.id}`, THO)).json();
      const url = `/v1/chats/${id}/messages`;
      const { items } = (await app.inject({ url, headers: KHACH })).json();
      expect(items).toHaveLength(1);
      const message = items[0];
      expect(message).toMatchObject({
        senderUid: 'system', senderRole: 'system', clientMsgId: `pay-${tx.id}`,
        text: 'Đã nhận 1.500.000 đ · Phát sinh #1 · Nhà anh An',
        system: {
          type: 'payment', projectId: project.id, projectName: 'Nhà anh An', changeOrderId: order.id,
          label: 'Phát sinh #1', title: 'Vận chuyển', method: 'transfer', amountVnd: 1_500_000,
          receivedVnd: 1_500_000, remainingVnd: 500_000, totalVnd: 2_000_000, status: 'partial',
          requestId: request.id, code: request.code, transactionAt: tx.transactionAt,
          gateway: tx.gateway, referenceCode: tx.referenceCode,
        },
      });
      for (const { events } of [tho, kh]) {
        await waitFor(() => events.find((e) => e.type === 'message.new'));
        expect(events).toEqual([{ type: 'message.new', conversationId: id, message }]);
      }
      expect(other.events).toEqual([]);
      for (const headers of [THO, KHACH]) {
        const chat = await app.inject({ url: `/v1/chats/${id}`, headers });
        expect(chat.json()).toMatchObject({ unread: 1, lastMessage: { seq: message.seq, preview: message.text } });
        expect((await post(app, url, headers, { clientMsgId: 'reply', text: 'OK', replyToId: message.id })).statusCode).toBe(400);
      }
    } finally {
      for (const { ws } of [tho, kh, other]) ws.terminate();
      await app.close();
    }
  });

  it('tin mới và đã xem tới cả 2 bên; typing chỉ tới bên kia; người lạ không nhận / không gửi được', async () => {
    const app = await testApp();
    const { client } = await setupProject(app);
    const conv = (await app.inject({ method: 'POST', url: `/v1/chats/by-client/${client.id}`, headers: THO })).json();
    const tho = await connect(app, THO);
    const kh = await connect(app, KHACH);
    const la = await connect(app, NGUOI_LA);

    const sent = await app.inject({ method: 'POST', url: `/v1/chats/${conv.id}/messages`, headers: KHACH, payload: { clientMsgId: 'x1', text: 'Chào anh' } });
    const got = await waitFor(() => tho.events.find((e) => e.type === 'message.new'));
    expect(got).toMatchObject({ conversationId: conv.id, message: { id: sent.json().id, text: 'Chào anh' } });
    await waitFor(() => kh.events.find((e) => e.type === 'message.new'));
    // Gửi lại trùng clientMsgId: không phát lần 2.
    await app.inject({ method: 'POST', url: `/v1/chats/${conv.id}/messages`, headers: KHACH, payload: { clientMsgId: 'x1', text: 'Chào anh' } });

    await app.inject({ method: 'POST', url: `/v1/chats/${conv.id}/read`, headers: THO, payload: { seq: sent.json().seq } });
    expect(await waitFor(() => kh.events.find((e) => e.type === 'conversation.read'))).toMatchObject({ uid: 'tho1', lastReadSeq: sent.json().seq });

    tho.ws.send(JSON.stringify({ type: 'typing', conversationId: conv.id }));
    expect(await waitFor(() => kh.events.find((e) => e.type === 'typing'))).toMatchObject({ conversationId: conv.id, uid: 'tho1' });
    // Người lạ gõ vào cuộc không phải của mình: không ai nhận.
    la.ws.send(JSON.stringify({ type: 'typing', conversationId: conv.id }));
    la.ws.send('không phải json');
    await new Promise((r) => setTimeout(r, 100));
    expect(tho.events.filter((e) => e.type === 'typing')).toHaveLength(0);
    expect(kh.events.filter((e) => e.type === 'typing')).toHaveLength(1);
    expect(tho.events.filter((e) => e.type === 'message.new')).toHaveLength(1);
    expect(la.events).toHaveLength(0);

    for (const s of [tho, kh, la]) s.ws.terminate();
    await app.close();
  });
});
