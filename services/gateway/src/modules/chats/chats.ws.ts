import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import type { ChatEvent } from '../../realtime/chat-hub.js';
import { createWsTickets } from '../../realtime/ws-tickets.js';
import { conversationForUser } from '../../shared/access.js';
import { requireUser } from '../../shared/auth.js';

/** Mã đóng socket khi vé sai / hết hạn / đã dùng: app xin vé mới rồi nối lại. */
export const WS_CLOSE_BAD_TICKET = 4401;
const HEARTBEAT_MS = 30_000;
const TYPING_MIN_GAP_MS = 2_000;

const Incoming = z.discriminatedUnion('type', [
  z.object({ type: z.literal('typing'), conversationId: z.string().min(1).max(64) }),
  z.object({ type: z.literal('ping') }),
]);

/**
 * E7 [4]: WebSocket chat (ADR-0015). Server → app: `message.new`, `conversation.read`, `typing`.
 * App → server: `typing` (chuyển cho bên kia sau khi kiểm quyền), `ping` (→ `pong`). Tin nhắn gửi bằng HTTP.
 */
export async function chatsWsRoutes(app: FastifyInstance, { store, chatHub }: Deps) {
  const tickets = createWsTickets();

  app.post('/v1/chats/ws-ticket', async (req) => ({
    ticket: tickets.issue(requireUser(req, 'contractor', 'client')),
    expiresInS: tickets.ttlS,
  }));

  app.get<{ Querystring: { ticket?: string } }>('/v1/chats/ws', { websocket: true }, (socket, req) => {
    const user = tickets.redeem(req.query.ticket);
    if (!user || (user.role !== 'contractor' && user.role !== 'client')) {
      socket.close(WS_CLOSE_BAD_TICKET, 'ticket');
      return;
    }
    const send = (e: ChatEvent | { type: 'pong' }) => {
      if (socket.readyState === socket.OPEN) socket.send(JSON.stringify(e));
    };
    const detach = chatHub.attach(user.uid, send);
    const lastTyping = new Map<string, number>();

    // Socket chết (mất mạng không báo) → không có pong → đóng hẳn để gỡ khỏi hub.
    let alive = true;
    socket.on('pong', () => {
      alive = true;
    });
    const heartbeat = setInterval(() => {
      if (!alive) return socket.terminate();
      alive = false;
      socket.ping();
    }, HEARTBEAT_MS);

    socket.on('message', async (raw: Buffer) => {
      let msg: z.infer<typeof Incoming>;
      try {
        msg = Incoming.parse(JSON.parse(raw.toString('utf8')));
      } catch {
        return; // JSON hỏng / loại lạ: bỏ qua.
      }
      if (msg.type === 'ping') return send({ type: 'pong' });
      const now = Date.now();
      if (now - (lastTyping.get(msg.conversationId) ?? 0) < TYPING_MIN_GAP_MS) return;
      lastTyping.set(msg.conversationId, now);
      try {
        const { conv, client, role } = await conversationForUser(store, user, msg.conversationId);
        const peer = role === 'contractor' ? client.linkedUid : conv.contractorId;
        if (peer) chatHub.publish([peer], { type: 'typing', conversationId: conv.id, uid: user.uid });
      } catch {
        // Không có quyền với cuộc này: im lặng, không báo gì cho ai.
      }
    });

    socket.on('close', () => {
      clearInterval(heartbeat);
      detach();
    });
  });
}
