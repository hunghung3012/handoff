import type { FastifyInstance } from 'fastify';
import type { Deps } from '../../deps.js';
import { requireUser } from '../../shared/auth.js';
import { AppError } from '../../shared/errors.js';
import { CHAT_LIMITS, MessagesQuery, ReadBody, SendMessageBody, UploadFields } from './chats.schema.js';
import { chatsService } from './chats.service.js';

type P = { Params: { id: string } };

/** E7 [3]: API nhắn tin thợ ↔ khách (ADR-0015). Mọi route: thợ hoặc khách, quyền theo cuộc. */
export async function chatsRoutes(app: FastifyInstance, deps: Deps) {
  const svc = chatsService(deps);
  const who = (req: Parameters<typeof requireUser>[0]) => requireUser(req, 'contractor', 'client');

  app.get('/v1/chats', async (req) => ({ items: await svc.list(who(req)) }));

  app.get('/v1/chats/unread-count', async (req) => svc.unreadCount(who(req)));

  app.post<{ Params: { clientId: string } }>('/v1/chats/by-client/:clientId', async (req) =>
    svc.byClient(requireUser(req, 'contractor'), req.params.clientId),
  );

  app.post<{ Params: { projectId: string } }>('/v1/chats/by-project/:projectId', async (req) =>
    svc.byProject(who(req), req.params.projectId),
  );

  app.get<P>('/v1/chats/:id', async (req) => svc.get(who(req), req.params.id));

  app.get<P>('/v1/chats/:id/messages', async (req) => svc.messages(who(req), req.params.id, MessagesQuery.parse(req.query)));

  /** multipart/form-data: kind=image (mặc định), file lặp ≤ 10. Trả tệp chưa gắn tin. */
  app.post<P>('/v1/chats/:id/attachments', async (req, reply) => {
    const user = who(req);
    if (!req.isMultipart()) throw new AppError('VALIDATION_ERROR', 'Cần multipart/form-data');
    const fields: Record<string, string> = {};
    const parts: { data: Buffer; mime?: string; fileName?: string }[] = [];
    for await (const part of req.parts()) {
      if (part.type === 'file') {
        const data = await part.toBuffer();
        if (part.file.truncated || data.length > CHAT_LIMITS.fileMaxBytes) throw new AppError('PAYLOAD_TOO_LARGE', 'Tệp quá 10 MB');
        parts.push({ data, ...(part.mimetype ? { mime: part.mimetype } : {}), ...(part.filename ? { fileName: part.filename } : {}) });
      } else {
        fields[part.fieldname] = String(part.value);
      }
    }
    const items = await svc.upload(user, req.params.id, parts, UploadFields.parse(fields));
    reply.status(201);
    return { items };
  });

  app.post<P>('/v1/chats/:id/messages', async (req, reply) => {
    const { message, created, conv, client } = await svc.send(who(req), req.params.id, SendMessageBody.parse(req.body));
    // E7 [4]: cả 2 bên (người gửi mở nhiều máy cũng thấy). Gửi lại trùng thì không phát lại.
    if (created) deps.chatHub.publish(svc.participants(conv, client), { type: 'message.new', conversationId: conv.id, message });
    reply.status(created ? 201 : 200);
    return message;
  });

  app.post<P>('/v1/chats/:id/read', async (req) => {
    const user = who(req);
    const { lastReadSeq, changed, conv, client } = await svc.read(user, req.params.id, ReadBody.parse(req.body).seq);
    // E7 [4]: bên kia hiện "Đã xem"; máy khác của chính mình xoá chấm chưa đọc.
    if (changed) {
      deps.chatHub.publish(svc.participants(conv, client), { type: 'conversation.read', conversationId: conv.id, uid: user.uid, lastReadSeq });
    }
    return { lastReadSeq };
  });

  app.get<P>('/v1/chat-attachments/:id/url', async (req) => svc.attachmentUrl(who(req), req.params.id));
}
